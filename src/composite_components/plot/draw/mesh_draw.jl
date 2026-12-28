"""
Screen-space triangles with a colour per vertex, in the order they were added.

Positions are in the same coordinate space every other primitive here draws in — points, y down —
and `indices` is 0-based, matching `draw_rectangle`'s faces.
"""
struct TriangleMesh
    positions::Vector{Point2f}
    colors::Vector{Vec4{Float32}}
    indices::Vector{NgonFace{3,UInt32}}
end

TriangleMesh() = TriangleMesh(Point2f[], Vec4{Float32}[], NgonFace{3,UInt32}[])

function empty_scratch!(mesh::TriangleMesh)
    empty!(mesh.positions)
    empty!(mesh.colors)
    empty!(mesh.indices)
    return mesh
end

"""Meshes built for one draw (`ScratchPool`)."""
const TRIANGLE_MESH_SCRATCH = ScratchPool{TriangleMesh}()

"""`Float32` vectors built for one draw, such as a mesh's per-vertex depths (`ScratchPool`)."""
const FLOAT32_SCRATCH = ScratchPool{Vector{Float32}}()

"""
How many triangles the mesh holds.
"""
triangle_count(mesh::TriangleMesh)::Int = length(mesh.indices)

"""
Append one flat-shaded triangle.
"""
function add_triangle!(mesh::TriangleMesh, a::Point2f, b::Point2f, c::Point2f, color::Vec4{Float32})
    base = UInt32(length(mesh.positions))
    push!(mesh.positions, a, b, c)
    push!(mesh.colors, color, color, color)
    push!(mesh.indices, NgonFace{3,UInt32}((base, base + UInt32(1), base + UInt32(2))))
    return mesh
end

"""
Append one flat-shaded convex quad, as two triangles. Corners in order around the quad.
"""
function add_quad!(mesh::TriangleMesh, a::Point2f, b::Point2f, c::Point2f, d::Point2f, color::Vec4{Float32})
    base = UInt32(length(mesh.positions))
    push!(mesh.positions, a, b, c, d)
    push!(mesh.colors, color, color, color, color)
    push!(mesh.indices, NgonFace{3,UInt32}((base, base + UInt32(1), base + UInt32(2))))
    push!(mesh.indices, NgonFace{3,UInt32}((base + UInt32(2), base + UInt32(3), base)))
    return mesh
end

"""
Append a line segment as a rectangle of `width` points centred on it.

A mesh line has to be geometry rather than a `LineBatch` entry, because it must be composited
*between* two facets of the same mesh — a batched line pass would draw every edge over every fill,
including the edges of facets hidden behind the surface. The price is that these lines are not
anti-aliased; they are hairlines over a filled surface, where that is not what the eye is reading.

A zero-length segment is skipped: it has no direction to give the rectangle a normal from.
"""
function add_segment!(mesh::TriangleMesh, a::Point2f, b::Point2f, width::Float32, color::Vec4{Float32})
    dx = b[1] - a[1]
    dy = b[2] - a[2]
    length_squared = dx * dx + dy * dy
    length_squared > 0.0f0 || return mesh

    inverse_length = 1.0f0 / sqrt(length_squared)
    half = max(0.25f0, width / 2.0f0)
    offset_x = -dy * inverse_length * half
    offset_y = dx * inverse_length * half

    add_quad!(mesh,
        Point2f(a[1] + offset_x, a[2] + offset_y),
        Point2f(b[1] + offset_x, b[2] + offset_y),
        Point2f(b[1] - offset_x, b[2] - offset_y),
        Point2f(a[1] - offset_x, a[2] - offset_y),
        color)
    return mesh
end

draw_triangle_mesh(::RenderBackend, ::TriangleMesh, ::Mat4{Float32}) = nothing

"""
    draw_triangle_mesh(backend, mesh, projection_matrix)

Draw every triangle of `mesh`, in order, with no depth test.
"""
function draw_triangle_mesh(::GLBackend, mesh::TriangleMesh, projection_matrix::Mat4{Float32})
    isempty(mesh.indices) && return nothing

    buffers = GL.generate_buffers(prog[], position=mesh.positions, color=mesh.colors)
    vao = GL.VertexArray(buffers, mesh.indices)

    GL.bind(prog[])
    with_vao(vao) do
        GL.gluniform(prog[], :mode, QUAD_MODE_COLOR)
        GL.gluniform(prog[], :projection, projection_matrix)
        GL.draw(vao)
    end
    return nothing
end
