"""
    MeshPlotElement(vertices, faces; color, vertex_values, face_values, colormap=:viridis, value_range,
        nan_color, show_edges=false, edge_color, edge_width=1, label="", muted=false)

A triangle mesh in data space: a finite-element grid, a triangulated region. `vertices` are `Point2`s
and `faces` triples of 1-based indices into them, wound either way.

The triangles are filled in `color`, or by a value: `vertex_values` (one per vertex, shaded between
them) or `face_values` (one per triangle, flat), on `colormap` over `value_range` — the finite values'
extent when it is not given. A triangle with a NaN value is drawn in `nan_color`; one with a corner
that is not finite is left out. `show_edges` draws each edge once, over the fill; a transparent
`color` leaves only the wireframe.

Shading between vertices blends their colours, so a triangle spanning much of the scale misses the
colours in between. SVG and PDF have no such shading: there a triangle is flat, in the colour of its
mean value.
"""
struct MeshPlotElement <: AbstractPlotElement
    vertices::Vector{Point2f}
    faces::Vector{NTuple{3,Int32}}
    color::Vec4{Float32}
    values::Vector{Float32}  # One per face or per vertex; empty when filled in `color`
    values_per_face::Bool
    colormap::Symbol
    value_range::Tuple{Float32,Float32}
    nan_color::Vec4{Float32}
    show_edges::Bool
    edge_color::Vec4{Float32}
    edge_width::Float32
    label::String
    muted::Bool
    hovered::Bool
end

function MeshPlotElement(vertices::AbstractVector{<:Point2}, faces::AbstractVector{<:NTuple{3,Integer}};
    color::Vec4{Float32}=Vec4{Float32}(0.4f0, 0.6f0, 0.8f0, 1.0f0),
    vertex_values::Union{Nothing,AbstractVector{<:Real}}=nothing,
    face_values::Union{Nothing,AbstractVector{<:Real}}=nothing,
    colormap::Symbol=:viridis,
    value_range::Union{Nothing,Tuple{Real,Real}}=nothing,
    nan_color::Vec4{Float32}=Vec4{Float32}(1.0f0, 0.0f0, 1.0f0, 1.0f0),
    show_edges::Bool=false,
    edge_color::Vec4{Float32}=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.5f0),
    edge_width::Real=1.0f0,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::MeshPlotElement
    vertex_count = length(vertices)
    for face in faces
        all(index -> 1 <= index <= vertex_count, face) ||
            throw(ArgumentError("a mesh face has a vertex index outside 1:$(vertex_count)"))
    end
    vertex_values === nothing || face_values === nothing ||
        throw(ArgumentError("a mesh takes vertex_values or face_values, not both"))

    values = if vertex_values !== nothing
        length(vertex_values) == vertex_count ||
            throw(DimensionMismatch("$(length(vertex_values)) vertex values for $(vertex_count) vertices"))
        float32_data(vertex_values)
    elseif face_values !== nothing
        length(face_values) == length(faces) ||
            throw(DimensionMismatch("$(length(face_values)) face values for $(length(faces)) faces"))
        float32_data(face_values)
    else
        Float32[]
    end
    limits = if value_range === nothing
        low, high = finite_extrema(values)
        isnan(low) ? (0.0f0, 1.0f0) : (low, high)
    else
        (Float32(value_range[1]), Float32(value_range[2]))
    end

    return MeshPlotElement(convert(Vector{Point2f}, vertices), convert(Vector{NTuple{3,Int32}}, faces), color,
        values, face_values !== nothing, colormap, limits, nan_color, show_edges, edge_color, Float32(edge_width),
        label, muted, hovered)
end

"""
Create a new MeshPlotElement from an existing element with keyword-based modifications.
"""
MeshPlotElement(elem::MeshPlotElement; color=elem.color, colormap=elem.colormap, value_range=elem.value_range,
    nan_color=elem.nan_color, show_edges=elem.show_edges, edge_color=elem.edge_color, edge_width=elem.edge_width,
    label=elem.label, muted=elem.muted, hovered=elem.hovered)::MeshPlotElement =
    MeshPlotElement(elem.vertices, elem.faces, color, elem.values, elem.values_per_face, colormap, value_range,
        nan_color, show_edges, edge_color, edge_width, label, muted, hovered)

toggle_mute(elem::MeshPlotElement) = MeshPlotElement(elem; muted=(!elem.muted))
toggle_hover(elem::MeshPlotElement) = MeshPlotElement(elem; hovered=(!elem.hovered))

function get_element_bounds(element::MeshPlotElement)::Tuple{Float32,Float32,Float32,Float32}
    min_x, max_x, min_y, max_y = Inf32, -Inf32, Inf32, -Inf32
    for vertex in element.vertices
        (isfinite(vertex[1]) && isfinite(vertex[2])) || continue
        min_x, max_x = min(min_x, vertex[1]), max(max_x, vertex[1])
        min_y, max_y = min(min_y, vertex[2]), max(max_y, vertex[2])
    end
    min_x > max_x && return (NaN32, NaN32, NaN32, NaN32)
    return (min_x, max_x, min_y, max_y)
end

"""
The colour of `value` on the mesh's scale; the middle of the colormap when the scale has no extent.
"""
function mesh_value_color(element::MeshPlotElement, value::Float32)::Vec4{Float32}
    isnan(value) && return element.nan_color
    low, high = element.value_range
    red, green, blue = colormap_color(element.colormap, high == low ? 0.5f0 : (value - low) / (high - low))
    return Vec4{Float32}(red, green, blue, 1.0f0)
end

"""
Whether a triangle can be drawn and its bounding box reaches into `bounds`.
"""
function mesh_face_visible(a::Point2f, b::Point2f, c::Point2f, bounds::Rectangle)::Bool
    (all(isfinite, a) && all(isfinite, b) && all(isfinite, c)) || return false
    return max(a[1], b[1], c[1]) >= bounds.x && min(a[1], b[1], c[1]) <= bounds.x + bounds.width &&
           max(a[2], b[2], c[2]) >= bounds.y && min(a[2], b[2], c[2]) <= bounds.y + bounds.height
end

"""
The fill of the triangles in view, in screen space. `flat` gives each triangle one colour, for a
backend that cannot shade between corners.
"""
function mesh_fill(element::MeshPlotElement, data_to_screen::D, bounds::Rectangle, flat::Bool)::TriangleMesh where {D}
    mesh = TriangleMesh()
    for (index, face) in enumerate(element.faces)
        a, b, c = element.vertices[face[1]], element.vertices[face[2]], element.vertices[face[3]]
        mesh_face_visible(a, b, c, bounds) || continue
        screen_a, screen_b, screen_c = Point2f(data_to_screen(a[1], a[2])...),
            Point2f(data_to_screen(b[1], b[2])...), Point2f(data_to_screen(c[1], c[2])...)
        if isempty(element.values)
            add_triangle!(mesh, screen_a, screen_b, screen_c, element.color)
        elseif element.values_per_face
            add_triangle!(mesh, screen_a, screen_b, screen_c, mesh_value_color(element, element.values[index]))
        else
            value_a, value_b, value_c = element.values[face[1]], element.values[face[2]], element.values[face[3]]
            mean_value = (value_a + value_b + value_c) / 3.0f0
            # A NaN corner makes the mean NaN, and the whole triangle `nan_color`.
            add_triangle!(mesh, screen_a, screen_b, screen_c, mesh_value_color(element, mean_value))
            if !flat && !isnan(mean_value)
                mesh.colors[end-2] = mesh_value_color(element, value_a)
                mesh.colors[end-1] = mesh_value_color(element, value_b)
                mesh.colors[end] = mesh_value_color(element, value_c)
            end
        end
    end
    return mesh
end

"""
The edges of the triangles in view, in screen space, one two triangles share only once — twice would
draw a translucent one darker.
"""
function mesh_edges(element::MeshPlotElement, data_to_screen::D, bounds::Rectangle)::LineBatch where {D}
    batch = LineBatch()
    drawn = Set{Tuple{Int32,Int32}}()
    for face in element.faces
        mesh_face_visible(element.vertices[face[1]], element.vertices[face[2]], element.vertices[face[3]], bounds) || continue
        for (from, to) in ((face[1], face[2]), (face[2], face[3]), (face[3], face[1]))
            edge = minmax(from, to)
            edge in drawn && continue
            push!(drawn, edge)
            start, stop = element.vertices[from], element.vertices[to]
            add_line!(batch, Point2f[Point2f(data_to_screen(start[1], start[2])...), Point2f(data_to_screen(stop[1], stop[2])...)],
                element.edge_color, element.edge_width)
        end
    end
    return batch
end

function draw_plot_element_culled(element::MeshPlotElement, data_to_screen::D, transform::PlotTransform,
    projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    if !isempty(element.values) || element.color[4] > 0.0f0
        fill = mesh_fill(element, data_to_screen, effective_bounds, vector_output(current_backend()))
        draw_triangle_mesh(current_backend(), fill, projection_matrix)
    end
    if element.show_edges
        draw_lines(current_backend(), mesh_edges(element, data_to_screen, effective_bounds), projection_matrix;
            anti_aliasing_width=style.anti_aliasing_width)
    end
    return
end
