# ── What a kind of axes does: the interface `render_plot3_content` calls ──────
#
# Every method here has a default that does nothing, so a kind of axes defines only what it draws.
# The two it must define are `plot3_axes_layout` (with a layout type of its own) and
# `plot3_axes_fit` for that layout. See `axes_types.jl` for what each step is for.

"""
    resolve_plot3_axes(axes, elements) -> AbstractAxes3

The axes as they are drawn this frame: an auto-scaled radial scale replaced by the data's extent.
The elements are drawn with these, so nothing downstream asks "auto or not".
"""
resolve_plot3_axes(axes::AbstractAxes3, ::Vector{<:AbstractPlotElement})::AbstractAxes3 = axes

"""
    plot3_axes_layout(axes, axes_style, style, elements, x, y, width, height) -> layout or nothing

What the axes decide before anything is drawn — the area the box is fitted into (the frame less
the room their labels need), and whatever they rule it with — as a layout of their own type, or
`nothing` when the frame has no room left.
"""
function plot3_axes_layout end

"""
    plot3_axes_fit(layout, azimuth, elevation, zoom) -> SurfaceProjection

The box fitted into the layout's area seen from this angle, before the camera's target is applied
(`surface_targeted`). Also the plot's `refit` for an orbit about a picked point, so it must be a
function of its arguments and the layout alone.
"""
function plot3_axes_fit end

"""Drawn before the elements, behind them all — a box's back walls."""
draw_plot3_axes_backdrop(layout, axes_style::AbstractAxes3Style, ::Plot3Style,
    ::SurfaceProjection, ::Mat4{Float32}) = nothing

"""
Decoration sorted with the elements, so the data hides what is behind it — a shell, rings, spokes.
"""
collect_plot3_axes_primitives!(primitives::Vector{Plot3Primitive}, layout,
    ::AbstractAxes3Style, ::Plot3Style, ::SurfaceProjection) = primitives

"""Drawn after everything, outside the depth order — tick labels, ring labels."""
draw_plot3_axes_labels(layout, ::AbstractAxes3Style, ::Plot3Style,
    ::Vector{<:AbstractPlotElement}, ::SurfaceProjection, ::Mat4{Float32}) = nothing

"""
    plot3_axes_gesture(axes, elements, input) -> Union{Nothing,AbstractAxes3}

The axes this frame's input moves them to, or `nothing` when it does not concern them — in which
case it goes to the camera. Asked only with the pointer over the plot.
"""
plot3_axes_gesture(::AbstractAxes3, ::Vector{<:AbstractPlotElement}, ::InputState) = nothing

"""What a double-click leaves of the axes: a radial scale handed back to auto-scaling."""
reset_plot3_axes(axes::AbstractAxes3)::AbstractAxes3 = axes

"""
    plot3_radial_map(axes, coords) -> Plot3RadialMap

How the radius of a point given in `coords` is drawn on these axes: through their scale when
`coords` is their own system, as a length otherwise (see `coordinates.jl`).
"""
plot3_radial_map(::AbstractAxes3, ::Symbol)::Plot3RadialMap = PLOT3_LENGTH_RADIUS

"""
    fit_plot3_points(area, azimuth, elevation, zoom, points, x_range, y_range, z_range, z_aspect)

A projection that places `points` (box space) inside `area` seen from this angle: scaled to the
extent they project to and centred on that extent. What the shell and the cylinder are fitted by,
since part of either has a silhouette that is not centred on the box's middle — half a sphere seen
edge-on is a half-disc. The ranges are the data ranges the box spans, which is what
`surface_cube_point` maps through.
"""
function fit_plot3_points(area::Rectangle, azimuth::Float32, elevation::Float32, zoom::Float32,
    points, x_range::Tuple{Float32,Float32}, y_range::Tuple{Float32,Float32},
    z_range::Tuple{Float32,Float32}, z_aspect::Float32)::SurfaceProjection

    right, up, view = surface_view_axes(azimuth, elevation)
    minimum_u, maximum_u = Inf32, -Inf32
    minimum_v, maximum_v = Inf32, -Inf32
    for point in points
        u = point[1] * right[1] + point[2] * right[2] + point[3] * right[3]
        v = point[1] * up[1] + point[2] * up[2] + point[3] * up[3]
        minimum_u = min(minimum_u, u)
        maximum_u = max(maximum_u, u)
        minimum_v = min(minimum_v, v)
        maximum_v = max(maximum_v, v)
    end
    if !(minimum_u <= maximum_u)
        minimum_u, maximum_u, minimum_v, maximum_v = -1.0f0, 1.0f0, -1.0f0, 1.0f0
    end

    span_u = max(maximum_u - minimum_u, eps(Float32))
    span_v = max(maximum_v - minimum_v, eps(Float32))
    scale = zoom * min(area.width / span_u, area.height / span_v)

    return SurfaceProjection(
        area.x + area.width / 2.0f0 - scale * (minimum_u + maximum_u) / 2.0f0,
        area.y + area.height / 2.0f0 + scale * (minimum_v + maximum_v) / 2.0f0,
        scale, right, up, view, x_range, y_range, z_range, z_aspect, area)
end

"""
How finely a curved silhouette is sampled per angular axis when fitting it to the frame. Coarse on
purpose: this measures a smooth patch's outline, and a few hundred points settle it to well under a
pixel.
"""
const PLOT3_FIT_SAMPLES = 24

# ── Curves of decoration, sorted with the data ────────────────────────────────

"""
How finely a circle of decoration is drawn. A curve here is a chain of straight segments, each
sorted into the depth order on its own, so this is both the smoothness of the circle and the
resolution at which the data can cut through it.
"""
const PLOT3_CURVE_SEGMENTS = 72

"""
Chain a curve sampled at `PLOT3_CURVE_SEGMENTS` steps into depth-carrying segments. `point(step)`
takes a parameter in `[0, 1]` and answers a point in box coordinates.
"""
function push_plot3_curve!(primitives::Vector{Plot3Primitive}, projection::SurfaceProjection,
    color::Vec4{Float32}, width::Float32, point::Function; segments::Int=PLOT3_CURVE_SEGMENTS)

    previous_cube = point(0.0f0)
    previous = surface_project_cube(projection, previous_cube)
    previous_depth = surface_depth_cube(projection, previous_cube)

    for step in 1:segments
        cube = point(Float32(step) / Float32(segments))
        projected = surface_project_cube(projection, cube)
        depth = surface_depth_cube(projection, cube)
        push!(primitives, Plot3Segment((previous_depth + depth) / 2.0f0, previous, projected, width, color))
        previous, previous_depth = projected, depth
    end
    return primitives
end
