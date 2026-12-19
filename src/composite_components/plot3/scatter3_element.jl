"""
A cloud of points in three dimensions — the 3D counterpart of `ScatterPlotElement`.

Each point is drawn as a disc of `marker_size` screen points, sorted against everything else in the
plot by its own depth, so a point behind a surface is hidden by it and one in front is drawn over
it. The markers do not shrink with distance: a marker is a thing you look *at* rather than a thing
in the scene, and one that got smaller further away would make the far elements of an array look
like different elements from the near ones.

Colour comes from one of two places and never both. With `values`, each point is coloured by its
own number through `colormap`, stretched across `value_range` — a cloud carrying a measurement.
Without, every point takes the flat `color` — a cloud that is a *layout*, which is what an array
geometry is.

The third axis is the points' own z extent, which is what a plot with nothing but a scatter in it
scales its height by.

`frame` (a `Frame3`, the identity by default) places points given in a body's own coordinates — an
array's element positions on a vehicle, say. `coords` says what the points are: `:cartesian`
(x, y, z), `:spherical` (r, θ, φ) or `:cylindrical` (ρ, φ, z) — see `coordinates.jl`. On axes whose
radius is a scale, a radius in their own system is a value read on it: a peak marked at its gain.
"""
struct Scatter3Element <: AbstractPlot3Element
    points::Vector{Point3f}
    values::Vector{Float32}          # Empty for a flat-coloured cloud
    value_range::Tuple{Float32,Float32}
    color::Vec4{Float32}
    colormap::Symbol
    marker_size::Float32             # Screen points, diameter
    frame::Frame3                    # Where the points are given: the plot's, by default
    coords::Symbol                   # :cartesian, :spherical or :cylindrical
    label::String
    muted::Bool
    hovered::Bool
end

"""Diameter of a scatter marker, in screen points, when nothing says otherwise."""
const SCATTER3_DEFAULT_MARKER_SIZE = 7.0f0

function Scatter3Element(points::AbstractVector{<:Point3};
    values::AbstractVector{<:Real}=Float32[],
    value_range::Union{Nothing,Tuple{Real,Real}}=nothing,
    color::Vec4{Float32}=Vec4{Float32}(0.35f0, 0.68f0, 0.95f0, 1.0f0),
    colormap::Symbol=:viridis,
    marker_size::Real=SCATTER3_DEFAULT_MARKER_SIZE,
    frame::Frame3=IDENTITY_FRAME,
    coords::Symbol=:cartesian,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::Scatter3Element

    data = Vector{Point3f}(points)
    measurements = Vector{Float32}(values)

    # A value per point or none at all. A partial list would leave some points coloured by data and
    # the rest by a default, which reads as a pattern in the data that is not there.
    isempty(measurements) || length(measurements) == length(data) ||
        throw(ArgumentError("a 3D scatter takes one value per point or none: $(length(measurements)) values, $(length(data)) points"))

    resolved_range = if value_range !== nothing
        (Float32(value_range[1]), Float32(value_range[2]))
    else
        something(plot3_finite_range(measurements), (0.0f0, 1.0f0))
    end

    return Scatter3Element(data, measurements, resolved_range, color, colormap,
        Float32(marker_size), frame, plot3_check_coordinates(coords), label, muted, hovered)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function Scatter3Element(elem::Scatter3Element;
    points=elem.points,
    values=elem.values,
    value_range=elem.value_range,
    color=elem.color,
    colormap=elem.colormap,
    marker_size=elem.marker_size,
    frame=elem.frame,
    coords=elem.coords,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)::Scatter3Element
    return Scatter3Element(points, values, value_range, color, colormap, marker_size,
        frame, plot3_check_coordinates(coords), label, muted, hovered)
end

toggle_mute(elem::Scatter3Element) = Scatter3Element(elem; muted=(!elem.muted))
toggle_hover(elem::Scatter3Element) = Scatter3Element(elem; hovered=(!elem.hovered))

"""
The points in the plot's coordinates: converted from `coords` (the radius through `map`), then
through `frame`. The points themselves when there is nothing to do.
"""
scatter3_world_points(element::Scatter3Element, map::Plot3RadialMap=PLOT3_LENGTH_RADIUS)::Vector{Point3f} =
    plot3_world_points(element.coords, element.frame, element.points, map)

plot3_radial_range(element::Scatter3Element, coords::Symbol)::Union{Nothing,Tuple{Float32,Float32}} =
    plot3_radial_extent(coords, element.coords, element.points)

"""
The x/y footprint of the cloud. A cloud of one point, or one that is flat in x or y — a linear
array along x is exactly that — still needs a box with width, so a degenerate extent is widened by
the shared `plot3_finite_range`.
"""
function get_element_bounds(element::Scatter3Element)::Tuple{Float32,Float32,Float32,Float32}
    points = scatter3_world_points(element)
    x_range = plot3_finite_range(point[1] for point in points)
    y_range = plot3_finite_range(point[2] for point in points)
    x_range === nothing && return (0.0f0, 1.0f0, 0.0f0, 1.0f0)
    return (x_range[1], x_range[2], y_range[1], y_range[2])
end

"""The heights the cloud occupies — its own z extent."""
plot3_value_range(element::Scatter3Element)::Union{Nothing,Tuple{Float32,Float32}} =
    plot3_finite_range(point[3] for point in scatter3_world_points(element))

"""
One disc per point, each at its own depth.

A point with a non-finite coordinate is dropped rather than drawn somewhere invented, the same rule
a surface's facets follow.
"""
function collect_plot3_primitives!(primitives::Vector{Plot3Primitive}, element::Scatter3Element,
    projection::SurfaceProjection, state::Plot3State, ::Plot3Style, ::NTuple{3,Float32})

    radius = max(element.marker_size / 2.0f0, 0.5f0)
    alpha_scale = element.muted ? 0.4f0 : 1.0f0

    value_low, value_high = element.value_range
    value_span = value_high - value_low
    value_span > 0.0f0 || (value_span = 1.0f0)

    for (index, point) in enumerate(scatter3_world_points(element, plot3_radial_map(state.axes, element.coords)))
        (isfinite(point[1]) && isfinite(point[2]) && isfinite(point[3])) || continue

        cube_point = surface_cube_point(projection, point[1], point[2], point[3])

        color = if isempty(element.values)
            Vec4{Float32}(element.color[1], element.color[2], element.color[3],
                element.color[4] * alpha_scale)
        else
            normalized = clamp((element.values[index] - value_low) / value_span, 0.0f0, 1.0f0)
            red, green, blue = colormap_color(element.colormap, normalized)
            Vec4{Float32}(red, green, blue, alpha_scale)
        end

        push!(primitives, Plot3Disc(
            surface_depth_cube(projection, cube_point),
            surface_project_cube(projection, cube_point),
            radius, color))
    end
    return primitives
end
