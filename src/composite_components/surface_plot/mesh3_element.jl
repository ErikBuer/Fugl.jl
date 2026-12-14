"""
A triangle mesh in three dimensions — a model read from a file (STL, OBJ, glTF…), drawn as lit
facets in the same box, and the same one sorted pass, as everything else in a 3D plot.

`faces` index `vertices`, one-based, three to a triangle; a vertex shared by several faces is stored
once. Every facet takes the flat `color`, lit by the plot's light (`plot3_facet_shade`) — a model
has no value to colour by, and its shape is what the shading is there to show.

`show_edges` outlines each facet, and is only drawn while the plot's `SurfaceState.show_mesh` is on
as well, as a surface's mesh lines are. `cull_back_faces` leaves out every facet whose front —
counter-clockwise, as STL, OBJ and glTF all wind them — faces away from the camera: half the work
for a closed model, and fewer facets the painter's sort can get wrong. A model that is not closed
(a plate, a reflector) or whose winding is inconsistent loses faces with it, so it is off unless
asked for.

The sort is by each facet's centre (see `plot3_element.jl`), exact for a convex model and close for
most others: long thin facets and parts that interlock can come out in the wrong order. A model
of a few hundred thousand facets is reduced before it gets here — the cost of a frame is its facets.
"""
struct Mesh3Element <: AbstractPlot3Element
    vertices::Vector{Point3f}
    faces::Vector{NTuple{3,Int32}}
    color::Vec4{Float32}
    show_edges::Bool
    cull_back_faces::Bool
    label::String
    muted::Bool
    hovered::Bool
end

function Mesh3Element(vertices::AbstractVector{<:Point3}, faces::AbstractVector{<:NTuple{3,Integer}};
    color::Vec4{Float32}=Vec4{Float32}(0.72f0, 0.74f0, 0.78f0, 1.0f0),
    show_edges::Bool=false,
    cull_back_faces::Bool=false,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::Mesh3Element
    vertex_count = length(vertices)
    # Checked once here rather than on every frame's walk over the faces.
    for face in faces
        all(index -> 1 <= index <= vertex_count, face) ||
            throw(ArgumentError("a mesh face indexes vertex $(face) of $(vertex_count)"))
    end
    return Mesh3Element(Vector{Point3f}(vertices), Vector{NTuple{3,Int32}}(faces), color,
        show_edges, cull_back_faces, label, muted, hovered)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function Mesh3Element(elem::Mesh3Element;
    vertices=elem.vertices,
    faces=elem.faces,
    color=elem.color,
    show_edges=elem.show_edges,
    cull_back_faces=elem.cull_back_faces,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)::Mesh3Element
    return Mesh3Element(vertices, faces, color, show_edges, cull_back_faces, label, muted, hovered)
end

toggle_mute(elem::Mesh3Element) = Mesh3Element(elem; muted=(!elem.muted))
toggle_hover(elem::Mesh3Element) = Mesh3Element(elem; hovered=(!elem.hovered))

"""The x/y footprint of the model's vertices."""
function get_element_bounds(element::Mesh3Element)::Tuple{Float32,Float32,Float32,Float32}
    x_range = plot3_finite_range(vertex[1] for vertex in element.vertices)
    y_range = plot3_finite_range(vertex[2] for vertex in element.vertices)
    (x_range === nothing || y_range === nothing) && return (0.0f0, 1.0f0, 0.0f0, 1.0f0)
    return (x_range[1], x_range[2], y_range[1], y_range[2])
end

"""The model's own z extent."""
plot3_value_range(element::Mesh3Element)::Union{Nothing,Tuple{Float32,Float32}} =
    plot3_finite_range(vertex[3] for vertex in element.vertices)

"""
One lit triangle per face, each at the depth of its centre, its edges after it at the same depth
when they are shown — the order a surface's facets and mesh lines keep (`build_surface_mesh`).

Every vertex is projected once, not once per face it belongs to. A face with a non-finite corner is
dropped, as a surface's facet is.
"""
function collect_plot3_primitives!(primitives::Vector{Plot3Primitive}, element::Mesh3Element,
    projection::SurfaceProjection, state::SurfaceState, style::SurfaceStyle,
    light::NTuple{3,Float32})

    vertex_count = length(element.vertices)
    cube = Vector{NTuple{3,Float32}}(undef, vertex_count)
    screen = Vector{Point2f}(undef, vertex_count)
    depth = Vector{Float32}(undef, vertex_count)
    for (index, vertex) in enumerate(element.vertices)
        point = surface_cube_point(projection, vertex[1], vertex[2], vertex[3])
        cube[index] = point
        screen[index] = surface_project_cube(projection, point)
        depth[index] = surface_depth_cube(projection, point)
    end

    alpha = element.color[4] * (element.muted ? 0.4f0 : 1.0f0)
    show_edges = state.show_mesh && element.show_edges
    view = projection.view

    for (a, b, c) in element.faces
        (isfinite(depth[a]) && isfinite(depth[b]) && isfinite(depth[c])) || continue

        normal = plot3_triangle_normal(cube[a], cube[b], cube[c])
        if element.cull_back_faces
            normal[1] * view[1] + normal[2] * view[2] + normal[3] * view[3] > 0.0f0 || continue
        end

        shade = plot3_facet_shade(normal, light, style.shading)
        color = Vec4{Float32}(element.color[1] * shade, element.color[2] * shade,
            element.color[3] * shade, alpha)
        face_depth = (depth[a] + depth[b] + depth[c]) / 3.0f0

        push!(primitives, plot3_triangle(face_depth, screen[a], screen[b], screen[c], color))
        if show_edges
            push!(primitives, plot3_segment(face_depth, screen[a], screen[b], style.mesh_width, style.mesh_color))
            push!(primitives, plot3_segment(face_depth, screen[b], screen[c], style.mesh_width, style.mesh_color))
            push!(primitives, plot3_segment(face_depth, screen[c], screen[a], style.mesh_width, style.mesh_color))
        end
    end
    return primitives
end

"""
The (unnormalized) normal of the triangle `a, b, c` in box coordinates — pointing out of its front
when the corners run counter-clockwise seen from there.
"""
function plot3_triangle_normal(a::NTuple{3,Float32}, b::NTuple{3,Float32}, c::NTuple{3,Float32})::NTuple{3,Float32}
    edge_a = (b[1] - a[1], b[2] - a[2], b[3] - a[3])
    edge_b = (c[1] - a[1], c[2] - a[2], c[3] - a[3])
    return (
        edge_a[2] * edge_b[3] - edge_a[3] * edge_b[2],
        edge_a[3] * edge_b[1] - edge_a[1] * edge_b[3],
        edge_a[1] * edge_b[2] - edge_a[2] * edge_b[1]
    )
end
