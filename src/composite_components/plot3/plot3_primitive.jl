"""
What one thing in a 3D plot looks like once it has been projected: screen geometry, a colour, and
the single depth it sorts by.

Each shape is a struct of its own (`Plot3Quad`, `Plot3Triangle`, `Plot3Segment`, `Plot3Disc`), and
what a shape means is a method on it (`emit_plot3_primitive!`, `plot3_primitive_reach`). Every one
has a `depth` and a `color`; the rest is the shape's own.

Everything in here is already in **screen space**. Projection happens while collecting, because an
element knows what its own geometry means and the mesh does not.
"""
abstract type AbstractPlot3Primitive end

"""
A filled convex quad, corners in order around it.
"""
struct Plot3Quad <: AbstractPlot3Primitive
    depth::Float32
    a::Point2f
    b::Point2f
    c::Point2f
    d::Point2f
    color::Vec4{Float32}
end

"""
A filled triangle — what a loaded mesh's faces arrive as.
"""
struct Plot3Triangle <: AbstractPlot3Primitive
    depth::Float32
    a::Point2f
    b::Point2f
    c::Point2f
    color::Vec4{Float32}
end

"""
A line of `width` screen points between two projected endpoints.
"""
struct Plot3Segment <: AbstractPlot3Primitive
    depth::Float32
    a::Point2f
    b::Point2f
    width::Float32
    color::Vec4{Float32}
end

"""
A filled disc of `radius` screen points, centred on a projected point — a marker.

Screen-space rather than a sphere in the box: a marker is a thing you look *at*, and one that
shrank with distance would make a far element of an array look like a different element from a
near one. This is the same choice the 2D scatter makes and for the same reason.
"""
struct Plot3Disc <: AbstractPlot3Primitive
    depth::Float32
    center::Point2f
    radius::Float32
    color::Vec4{Float32}
end

"""
The list a 3D plot collects into and sorts: a `Union` of the concrete primitives, not
`AbstractPlot3Primitive`.

This is the hot structure — a surface is thousands of these, sorted every frame the camera moves.
Every member is a bits type, so a `Vector` of this union stores them inline (a type tag byte beside
each) with no boxing, and a call on an element is split over the members at compile time rather
than dispatched at run time. `Vector{AbstractPlot3Primitive}` would be a vector of pointers, each
call a dynamic dispatch. Julia splits a union of at most four types, so a fifth shape needs thought
(or a measurement) before it joins.
"""
const Plot3Primitive = Union{Plot3Quad,Plot3Triangle,Plot3Segment,Plot3Disc}

"""Primitive lists built for one draw, and the buffers they are sorted with (`ScratchPool`)."""
const PLOT3_PRIMITIVE_SCRATCH = ScratchPool{Vector{Plot3Primitive}}()

"""
    sort_plot3_primitives!(primitives) -> primitives

Far to near, and **stable**: a facet's mesh lines are pushed straight after the fill they outline,
at its exact depth, and an unstable sort would put some of them behind it. `DEFAULT_STABLE`, Julia's
own stable sort, takes a scratch buffer, so a pooled one makes the sort allocate nothing;
`MergeSort` ignores one and allocates half the list on every sort.
"""
function sort_plot3_primitives!(primitives::Vector{Plot3Primitive})::Vector{Plot3Primitive}
    buffer = take_scratch!(PLOT3_PRIMITIVE_SCRATCH)
    sort!(primitives; by=primitive -> primitive.depth, alg=Base.Sort.DEFAULT_STABLE, scratch=buffer)
    give_back_scratch!(PLOT3_PRIMITIVE_SCRATCH, buffer)
    return primitives
end

"""
    push_plot3_line!(primitives, depth, a, b, width, color, line_style; phase=0) -> phase

A segment drawn in `line_style`: one `Plot3Segment`, or for a dashed pattern one per dash, each at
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
        push!(primitives, Plot3Segment(depth, a, b, width, color))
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
            push!(primitives, Plot3Segment(depth,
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
How many triangles a disc is drawn as.

Twelve: a marker is a few pixels across, where the thirteenth segment is not visible and the cost
is paid once per element of an array. A scatter of a thousand points is twelve thousand triangles,
which is the same order as a modest surface and still one draw call.
"""
const PLOT3_DISC_SEGMENTS = 12

"""
    emit_plot3_primitive!(mesh, primitive) -> mesh

Append one projected primitive to the mesh, as the triangles its shape is made of.
"""
emit_plot3_primitive!(mesh::TriangleMesh, quad::Plot3Quad) =
    add_quad!(mesh, quad.a, quad.b, quad.c, quad.d, quad.color)

emit_plot3_primitive!(mesh::TriangleMesh, triangle::Plot3Triangle) =
    add_triangle!(mesh, triangle.a, triangle.b, triangle.c, triangle.color)

emit_plot3_primitive!(mesh::TriangleMesh, segment::Plot3Segment) =
    add_segment!(mesh, segment.a, segment.b, segment.width, segment.color)

function emit_plot3_primitive!(mesh::TriangleMesh, disc::Plot3Disc)
    center = disc.center
    radius = max(disc.radius, 0.5f0)
    previous = Point2f(center[1] + radius, center[2])
    for step in 1:PLOT3_DISC_SEGMENTS
        angle = 2.0f0 * Float32(π) * Float32(step) / Float32(PLOT3_DISC_SEGMENTS)
        sin_angle, cos_angle = sincos(angle)
        current = Point2f(center[1] + radius * cos_angle, center[2] + radius * sin_angle)
        add_triangle!(mesh, center, previous, current, disc.color)
        previous = current
    end
    return mesh
end

"""
How far a primitive stands out toward the viewer from its depth, in screen points: a disc by its
radius, a segment by half its width, a flat facet not at all. The GPU path pulls a marker or a line
this far forward so a surface it sits on does not cut into it (`plot3_screen_vertex_array`).
"""
plot3_primitive_reach(::AbstractPlot3Primitive)::Float32 = 0.0f0
plot3_primitive_reach(segment::Plot3Segment)::Float32 = segment.width / 2.0f0
plot3_primitive_reach(disc::Plot3Disc)::Float32 = disc.radius
