"""
A line through points in three dimensions — a trajectory, a curve in space, the path a sweep takes.
The 3D counterpart of `LinePlotElement`.

Each segment is sorted by the depth of its own midpoint, so a curve that passes behind a surface
and comes out in front of it is hidden where it is behind and drawn over where it is in front — to
the resolution of its segments, which for a sampled curve is the resolution it has.

A non-finite point breaks the line: the segments either side of it are not drawn, and the line
resumes at the next finite point. A gap in the data is a gap, as it is on a 2D line.

`line_style` is laid out along the whole line rather than restarted at every point
(`push_plot3_line!`), so a densely sampled curve is still visibly dashed.

`frame` (a `Frame3`, the identity by default) places points given in a body's own coordinates.
`coords` says what the points are: `:cartesian` (x, y, z), `:spherical` (r, θ, φ) or `:cylindrical`
(ρ, φ, z) — see `coordinates.jl`. Only the points are converted, so a curve in angles follows its
arc as closely as it is sampled; on axes whose radius is a scale, a radius in their own system is a
value read on it — a pattern cut traced on the pattern, polar cuts stacked in a `CylindricalPlot`.
"""
struct Line3Element <: AbstractPlot3Element
    points::Vector{Point3f}
    color::Vec4{Float32}
    width::Float32                   # Screen points
    line_style::LinePattern
    frame::Frame3                    # Where the points are given: the plot's, by default
    coords::Symbol                   # :cartesian, :spherical or :cylindrical
    label::String
    muted::Bool
    hovered::Bool
end

const LINE3_DEFAULT_WIDTH = 1.5f0

function Line3Element(points::AbstractVector{<:Point3};
    color::Vec4{Float32}=Vec4{Float32}(0.35f0, 0.68f0, 0.95f0, 1.0f0),
    width::Real=LINE3_DEFAULT_WIDTH,
    line_style::LinePattern=SOLID,
    frame::Frame3=IDENTITY_FRAME,
    coords::Symbol=:cartesian,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::Line3Element
    return Line3Element(Vector{Point3f}(points), color, Float32(width), line_style, frame,
        plot3_check_coordinates(coords), label, muted, hovered)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function Line3Element(elem::Line3Element;
    points=elem.points,
    color=elem.color,
    width=elem.width,
    line_style=elem.line_style,
    frame=elem.frame,
    coords=elem.coords,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)::Line3Element
    return Line3Element(points, color, Float32(width), line_style, frame, plot3_check_coordinates(coords),
        label, muted, hovered)
end

toggle_mute(elem::Line3Element) = Line3Element(elem; muted=(!elem.muted))
toggle_hover(elem::Line3Element) = Line3Element(elem; hovered=(!elem.hovered))

"""
The points in the plot's coordinates: converted from `coords` (the radius through `map`), then
through `frame`. The points themselves when there is nothing to do.
"""
line3_world_points(element::Line3Element, map::Plot3RadialMap=PLOT3_LENGTH_RADIUS)::Vector{Point3f} =
    plot3_world_points(element.coords, element.frame, element.points, map)

plot3_radial_range(element::Line3Element, coords::Symbol)::Union{Nothing,Tuple{Float32,Float32}} =
    plot3_radial_extent(coords, element.coords, element.points)

function get_element_bounds(element::Line3Element)::Tuple{Float32,Float32,Float32,Float32}
    points = line3_world_points(element)
    x_range = plot3_finite_range(point[1] for point in points)
    y_range = plot3_finite_range(point[2] for point in points)
    (x_range === nothing || y_range === nothing) && return (0.0f0, 1.0f0, 0.0f0, 1.0f0)
    return (x_range[1], x_range[2], y_range[1], y_range[2])
end

plot3_value_range(element::Line3Element)::Union{Nothing,Tuple{Float32,Float32}} =
    plot3_finite_range(point[3] for point in line3_world_points(element))

"""
A segment per pair of consecutive finite points, each at its own midpoint's depth.
"""
function collect_plot3_primitives!(primitives::Vector{Plot3Primitive}, element::Line3Element,
    projection::SurfaceProjection, state::Plot3State, ::Plot3Style, ::NTuple{3,Float32})

    color = element.muted ?
            Vec4{Float32}(element.color[1], element.color[2], element.color[3], element.color[4] * 0.4f0) :
            element.color

    phase = 0.0f0
    previous = nothing
    for point in line3_world_points(element, plot3_radial_map(state.axes, element.coords))
        if !all(isfinite, (point[1], point[2], point[3]))
            previous = nothing
            continue
        end
        cube = surface_cube_point(projection, point[1], point[2], point[3])
        if previous !== nothing
            depth = (surface_depth_cube(projection, previous) + surface_depth_cube(projection, cube)) / 2.0f0
            phase = push_plot3_line!(primitives, depth, surface_project_cube(projection, previous),
                surface_project_cube(projection, cube), element.width, color, element.line_style; phase=phase)
        end
        previous = cube
    end
    return primitives
end
