"""
Anything a 3D plot can draw: a surface, a cloud of points, a field of arrows, a mesh.

The marker type is what makes a 3D plot's element list selective. `SurfacePlot` is handed a
`Vector{AbstractPlotElement}` like every other plot, and anything in it that is not one of these is
ignored rather than misdrawn — a 2D line element in a 3D plot has no third coordinate to be drawn
at, and inventing one would be inventing data.
"""
abstract type AbstractPlot3Element <: AbstractPlotElement end

"""
The extent of a 3D element's value axis — the third one, whatever it means for that element.

`nothing` from an element that has nothing to say about it. Note this is not the same question as
`get_element_bounds`, which is the x/y footprint every plot element answers: a 3D element answers
both, and they are different axes.
"""
plot3_value_range(::AbstractPlot3Element)::Union{Nothing,Tuple{Float32,Float32}} = nothing

"""
What one thing in a 3D plot looks like once it has been projected: screen geometry, a colour, and
the single depth it sorts by.

One concrete type with a kind tag rather than a type per shape, and that is deliberate. This is the
hot structure — a surface is thousands of these, sorted every frame the camera moves — so it is
stored in a plain `Vector` with no boxing and sorted by one `Float32` field. The four points cover
every shape here: a quad uses all four, a triangle the first three, a segment the first two, a disc
its centre alone.

Everything in here is already in **screen space**. Projection happens while collecting, because an
element knows what its own geometry means and the mesh does not.
"""
struct Plot3Primitive
    depth::Float32
    kind::Symbol                  # :quad, :triangle, :segment, :disc
    points::NTuple{4,Point2f}
    width::Float32                # segment width, or disc radius, in screen points
    color::Vec4{Float32}
end

const PLOT3_NO_POINT = Point2f(0.0f0, 0.0f0)

"""A filled convex quad, corners in order around it."""
plot3_quad(depth::Real, a::Point2f, b::Point2f, c::Point2f, d::Point2f, color::Vec4{Float32}) =
    Plot3Primitive(Float32(depth), :quad, (a, b, c, d), 0.0f0, color)

"""A filled triangle — what a loaded mesh's faces arrive as."""
plot3_triangle(depth::Real, a::Point2f, b::Point2f, c::Point2f, color::Vec4{Float32}) =
    Plot3Primitive(Float32(depth), :triangle, (a, b, c, PLOT3_NO_POINT), 0.0f0, color)

"""A line of `width` screen points between two projected endpoints."""
plot3_segment(depth::Real, a::Point2f, b::Point2f, width::Real, color::Vec4{Float32}) =
    Plot3Primitive(Float32(depth), :segment, (a, b, PLOT3_NO_POINT, PLOT3_NO_POINT), Float32(width), color)

"""
    push_plot3_line!(primitives, depth, a, b, width, color, line_style; phase=0) -> phase

A segment drawn in `line_style`: one `plot3_segment`, or for a dashed pattern one per dash, each at
`depth`. The rhythm is `dash_pattern_runs` — the line shader's and the vector exports' — so a dashed
arrow in a 3D plot has the dashes a dashed trace has beside it.

Dashes are laid out in screen space, which is where a dash's length is seen. `phase` is how far into
the pattern the segment starts and the return value how far it ended, so a polyline handed one
segment at a time carries its rhythm across the joints rather than starting every short segment
on a fresh dash — a dense curve would otherwise come out solid.
"""
function push_plot3_line!(primitives::Vector{Plot3Primitive}, depth::Real, a::Point2f, b::Point2f,
    width::Real, color::Vec4{Float32}, line_style::LinePattern; phase::Float32=0.0f0)::Float32

    runs = dash_pattern_runs(line_style, Float32(width))
    if isempty(runs)
        push!(primitives, plot3_segment(depth, a, b, width, color))
        return phase
    end

    dx = b[1] - a[1]
    dy = b[2] - a[2]
    total = sqrt(dx * dx + dy * dy)
    total > 0.0f0 || return phase
    period = sum(runs)

    # Walk the pattern from `phase`: find the run it falls in and how much of that run is left.
    position = mod(phase, period)
    index = 1
    while position >= runs[index]
        position -= runs[index]
        index = mod1(index + 1, length(runs))
    end
    remaining = runs[index] - position

    travelled = 0.0f0
    while travelled < total
        step = min(remaining, total - travelled)
        # Odd runs are drawn, even runs are the gaps between them.
        if isodd(index)
            start = travelled / total
            stop = (travelled + step) / total
            push!(primitives, plot3_segment(depth,
                Point2f(a[1] + dx * start, a[2] + dy * start),
                Point2f(a[1] + dx * stop, a[2] + dy * stop), width, color))
        end
        travelled += step
        remaining -= step
        if remaining <= 0.0f0
            index = mod1(index + 1, length(runs))
            remaining = runs[index]
        end
    end
    return mod(phase + total, period)
end

"""
A filled disc of `radius` screen points, centred on a projected point — a marker.

Screen-space rather than a sphere in the box: a marker is a thing you look *at*, and one that
shrank with distance would make a far element of an array look like a different element from a
near one. This is the same choice the 2D scatter makes and for the same reason.
"""
plot3_disc(depth::Real, center::Point2f, radius::Real, color::Vec4{Float32}) =
    Plot3Primitive(Float32(depth), :disc, (center, PLOT3_NO_POINT, PLOT3_NO_POINT, PLOT3_NO_POINT),
        Float32(radius), color)

"""
How many triangles a disc is drawn as.

Twelve: a marker is a few pixels across, where the thirteenth segment is not visible and the cost
is paid once per element of an array. A scatter of a thousand points is twelve thousand triangles,
which is the same order as a modest surface and still one draw call.
"""
const PLOT3_DISC_SEGMENTS = 12

"""
Append one projected primitive to the mesh.

The one place a `Plot3Primitive`'s kind is interpreted, which is why the kinds can stay a symbol
tag: nothing else ever branches on them.
"""
function emit_plot3_primitive!(mesh::TriangleMesh, primitive::Plot3Primitive)
    kind = primitive.kind
    points = primitive.points

    if kind === :quad
        add_quad!(mesh, points[1], points[2], points[3], points[4], primitive.color)
    elseif kind === :triangle
        add_triangle!(mesh, points[1], points[2], points[3], primitive.color)
    elseif kind === :segment
        add_segment!(mesh, points[1], points[2], primitive.width, primitive.color)
    elseif kind === :disc
        center = points[1]
        radius = max(primitive.width, 0.5f0)
        previous = Point2f(center[1] + radius, center[2])
        for step in 1:PLOT3_DISC_SEGMENTS
            angle = 2.0f0 * Float32(π) * Float32(step) / Float32(PLOT3_DISC_SEGMENTS)
            sin_angle, cos_angle = sincos(angle)
            current = Point2f(center[1] + radius * cos_angle, center[2] + radius * sin_angle)
            add_triangle!(mesh, center, previous, current, primitive.color)
            previous = current
        end
    end
    return mesh
end

"""
    collect_plot3_primitives!(primitives, element, projection, state, style, light)

Append everything `element` draws, projected and coloured, to the shared list.

`light` is the scene's light direction in box coordinates (`surface_light_direction`), for elements
that shade; a marker or a line ignores it. Muting is the element's own business — the
plot skips a muted element before it gets here, but an element that wants to draw itself faintly
rather than not at all may still consult its own flag.

The default method draws nothing, which is what makes a plot's element list able to hold things
this plot cannot show without either erroring or inventing a position for them.
"""
collect_plot3_primitives!(primitives::Vector{Plot3Primitive}, ::AbstractPlotElement,
    ::SurfaceProjection, ::SurfaceState, ::SurfaceStyle, ::NTuple{3,Float32}) = primitives

"""
Something a 3D plot draws in a call of its own rather than as triangles of the shared mesh — a
textured globe, whose picture is a texture the one-colour-per-vertex mesh cannot carry.

On screen a layer is drawn first in the plot's depth pass (`draw_plot3_gpu`) and must write its own
depth there, per vertex, as `surface_depth_cube` measures it. Without a depth buffer it would sort as
a whole, at `plot3_layer_depth` (`build_surface_draws`), which is exact only for something convex — a
planet, seen from outside. Anything a layer draws must also have a way to be drawn as primitives,
for the SVG and PDF backends, which have no textures (`collect_plot3_primitives!` under
`vector_output`).
"""
abstract type AbstractPlot3Layer end

"""
Bumped whenever something a plot draws arrives from the background (a globe's or a map's tile):
`Plot`'s and `SurfacePlot`'s cache keys include it, so a plot drawn while the thing was still on its
way is drawn again.
"""
const PLOT_ASYNC_GENERATION = Threads.Atomic{Int}(0)

"""How near the viewer a layer is, in the depth the shared mesh is sorted by."""
function plot3_layer_depth end

"""Draw a layer — nothing on a backend that cannot."""
draw_plot3_layer(::RenderBackend, ::AbstractPlot3Layer, ::Mat4{Float32}) = nothing

"""
    collect_plot3_layers!(layers, element, projection, state, style, light)

Append the layers `element` draws. Most elements draw none.
"""
collect_plot3_layers!(layers::Vector{AbstractPlot3Layer}, ::AbstractPlotElement,
    ::SurfaceProjection, ::SurfaceState, ::SurfaceStyle, ::NTuple{3,Float32}) = layers

"""
The extent a set of values covers, skipping anything non-finite, never zero-width.

Shared by the 3D elements that derive their axes from their own data rather than being told them,
and by `surface_value_range` when it gathers them.

A degenerate extent is returned **as it is**, zero-width, rather than widened here. Flat is the
normal case in three dimensions, not an edge case — a planar array has every element at z = 0, and
a linear one has every element at y = 0 as well — and how much room to give an axis that spans
nothing cannot be decided by looking at that axis alone. A metre of x against half a millimetre of
invented z is a box the data is a scratch on. `surface_axis_ranges` makes that decision, where all
three axes are in view.
"""
function plot3_finite_range(values)::Union{Nothing,Tuple{Float32,Float32}}
    low = Inf32
    high = -Inf32
    for value in values
        isfinite(value) || continue
        low = min(low, Float32(value))
        high = max(high, Float32(value))
    end
    low <= high || return nothing
    return (low, high)
end
