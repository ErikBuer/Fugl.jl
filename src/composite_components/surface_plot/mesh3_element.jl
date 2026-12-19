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

`frame` places the model in the scene (`Frame3`): vertices are in the model's own coordinates, and
the frame moves and turns them — a vehicle, and with `vehicle * mount` what is mounted on it.

On screen the model is drawn by the GPU with a depth buffer (`plot3_gpu_draw.jl`), so interlocking
parts are exact and turning it costs no work per facet. In a vector export, or beside an element
that has no `plot3_geometry`, it is sorted by each facet's centre (see `plot3_element.jl`): exact for
a convex model and close for most others, and long thin facets can come out in the wrong order.
"""
struct Mesh3Element <: AbstractPlot3Element
    vertices::Vector{Point3f}
    faces::Vector{NTuple{3,Int32}}
    color::Vec4{Float32}
    show_edges::Bool
    cull_back_faces::Bool
    frame::Frame3
    label::String
    muted::Bool
    hovered::Bool
end

function Mesh3Element(vertices::AbstractVector{<:Point3}, faces::AbstractVector{<:NTuple{3,Integer}};
    color::Vec4{Float32}=Vec4{Float32}(0.72f0, 0.74f0, 0.78f0, 1.0f0),
    show_edges::Bool=false,
    cull_back_faces::Bool=false,
    frame::Frame3=IDENTITY_FRAME,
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
        show_edges, cull_back_faces, frame, label, muted, hovered)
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
    frame=elem.frame,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)::Mesh3Element
    return Mesh3Element(vertices, faces, color, show_edges, cull_back_faces, frame, label, muted, hovered)
end

toggle_mute(elem::Mesh3Element) = Mesh3Element(elem; muted=(!elem.muted))
toggle_hover(elem::Mesh3Element) = Mesh3Element(elem; hovered=(!elem.hovered))

"""The model's vertices where its `frame` puts them."""
mesh3_world_vertices(element::Mesh3Element) =
    is_identity(element.frame) ? element.vertices :
    (frame_point(element.frame, vertex) for vertex in element.vertices)

"""The x/y footprint of the model's vertices, placed by its frame."""
function get_element_bounds(element::Mesh3Element)::Tuple{Float32,Float32,Float32,Float32}
    extent = plot3_point_extent(mesh3_world_vertices(element))
    extent === nothing && return (0.0f0, 1.0f0, 0.0f0, 1.0f0)
    return (extent[1][1], extent[2][1], extent[1][2], extent[2][2])
end

"""The model's own z extent, placed by its frame."""
function plot3_value_range(element::Mesh3Element)::Union{Nothing,Tuple{Float32,Float32}}
    extent = plot3_point_extent(mesh3_world_vertices(element))
    extent === nothing && return nothing
    return (extent[1][3], extent[2][3])
end

has_plot3_geometry(::Mesh3Element)::Bool = true

plot3_content_hash(element::Mesh3Element)::UInt =
    hash((plot3_bits_hash(element.faces, plot3_bits_hash(element.vertices)), element.color,
        element.show_edges, element.cull_back_faces, element.frame))

"""
One triangle per face, placed by the frame, in the model's flat colour; its three edges after it
when they are shown. A face with a non-finite corner is dropped, as a surface's facet is.
"""
function plot3_geometry(element::Mesh3Element, state::SurfaceState, style::SurfaceStyle)::Plot3Geometry
    world = collect(Point3f, mesh3_world_vertices(element))
    geometry = Plot3Geometry()
    sizehint!(geometry.positions, 3 * length(element.faces))
    show_edges = state.show_mesh && element.show_edges

    for (a, b, c) in element.faces
        corner_a, corner_b, corner_c = world[a], world[b], world[c]
        (all(isfinite, corner_a) && all(isfinite, corner_b) && all(isfinite, corner_c)) || continue
        push_plot3_triangle!(geometry, corner_a, corner_b, corner_c, element.color, element.cull_back_faces)
        if show_edges
            push_plot3_edge!(geometry, corner_a, corner_b, style.mesh_color, style.mesh_width)
            push_plot3_edge!(geometry, corner_b, corner_c, style.mesh_color, style.mesh_width)
            push_plot3_edge!(geometry, corner_c, corner_a, style.mesh_color, style.mesh_width)
        end
    end
    return geometry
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
