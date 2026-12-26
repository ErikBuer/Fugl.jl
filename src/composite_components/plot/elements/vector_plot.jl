"""
    VectorPlotElement(origins, vectors; scale=1, color, color_by_magnitude=false, colormap=:viridis,
        value_range, width=1.5, head_size=8, line_style=SOLID, label="", muted=false)

A field of arrows: `vectors[i]` drawn from `origins[i]`, both `Point2`s in data coordinates — the 2D
counterpart of `Vector3Element`, with the same options.

An arrow reaches `origin + scale * vector` on the axes, so on axes of unequal scale it is stretched
as the data is. Its head is `head_size` screen points long whatever the zoom, and never longer than
the arrow. With `color_by_magnitude` an arrow is coloured by its vector's length (before `scale`) on
`colormap` over `value_range`, the lengths' extent when it is not given. `line_style` patterns the
shaft only. An arrow of no length, or with a coordinate that is not finite, is left out.
"""
struct VectorPlotElement <: AbstractPlotElement
    origins::Vector{Point2f}
    vectors::Vector{Point2f}
    scale::Float32           # Multiplies every vector before it is drawn
    color::Vec4{Float32}
    color_by_magnitude::Bool
    colormap::Symbol
    value_range::Tuple{Float32,Float32}
    width::Float32           # Shaft width, screen points
    head_size::Float32       # Head length, screen points
    line_style::LinePattern
    label::String
    muted::Bool
    hovered::Bool
end

"""Half an arrowhead's width as a fraction of its length; the proportion of `Vector3Element`'s cone."""
const VECTOR_HEAD_RADIUS_FRACTION = 0.35f0

"""Length of one vector."""
vector_magnitude(vector::Point2f)::Float32 = hypot(vector[1], vector[2])

function VectorPlotElement(origins::AbstractVector{<:Point2}, vectors::AbstractVector{<:Point2};
    scale::Real=1.0f0,
    color::Vec4{Float32}=Vec4{Float32}(0.95f0, 0.75f0, 0.30f0, 1.0f0),
    color_by_magnitude::Bool=false,
    colormap::Symbol=:viridis,
    value_range::Union{Nothing,Tuple{Real,Real}}=nothing,
    width::Real=1.5f0,
    head_size::Real=8.0f0,
    line_style::LinePattern=SOLID,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::VectorPlotElement
    length(origins) == length(vectors) ||
        throw(DimensionMismatch("$(length(vectors)) vectors for $(length(origins)) origins"))
    starts = convert(Vector{Point2f}, origins)
    deltas = convert(Vector{Point2f}, vectors)
    limits = if value_range === nothing
        low, high = Inf32, -Inf32
        for delta in deltas
            magnitude = vector_magnitude(delta)
            isfinite(magnitude) && ((low, high) = (min(low, magnitude), max(high, magnitude)))
        end
        low > high ? (0.0f0, 1.0f0) : (low, high)
    else
        (Float32(value_range[1]), Float32(value_range[2]))
    end
    return VectorPlotElement(starts, deltas, Float32(scale), color, color_by_magnitude, colormap, limits,
        Float32(width), Float32(head_size), line_style, label, muted, hovered)
end

"""
Create a new VectorPlotElement from an existing element with keyword-based modifications.
"""
VectorPlotElement(elem::VectorPlotElement; scale=elem.scale, color=elem.color,
    color_by_magnitude=elem.color_by_magnitude, colormap=elem.colormap, value_range=elem.value_range,
    width=elem.width, head_size=elem.head_size, line_style=elem.line_style, label=elem.label, muted=elem.muted,
    hovered=elem.hovered)::VectorPlotElement =
    VectorPlotElement(elem.origins, elem.vectors, scale, color, color_by_magnitude, colormap, value_range,
        width, head_size, line_style, label, muted, hovered)

toggle_mute(elem::VectorPlotElement) = VectorPlotElement(elem; muted=(!elem.muted))
toggle_hover(elem::VectorPlotElement) = VectorPlotElement(elem; hovered=(!elem.hovered))

"""
What the arrows cover, tips included.
"""
function get_element_bounds(element::VectorPlotElement)::Tuple{Float32,Float32,Float32,Float32}
    min_x, max_x, min_y, max_y = Inf32, -Inf32, Inf32, -Inf32
    for (origin, vector) in zip(element.origins, element.vectors)
        tip = origin + element.scale * vector
        (all(isfinite, origin) && all(isfinite, tip)) || continue
        min_x, max_x = min(min_x, origin[1], tip[1]), max(max_x, origin[1], tip[1])
        min_y, max_y = min(min_y, origin[2], tip[2]), max(max_y, origin[2], tip[2])
    end
    min_x > max_x && return (NaN32, NaN32, NaN32, NaN32)
    return (min_x, max_x, min_y, max_y)
end

"""
The colour of an arrow whose vector is `magnitude` long.
"""
function vector_color(element::VectorPlotElement, magnitude::Float32)::Vec4{Float32}
    element.color_by_magnitude || return element.color
    low, high = element.value_range
    red, green, blue = colormap_color(element.colormap, high == low ? 0.5f0 : (magnitude - low) / (high - low))
    return Vec4{Float32}(red, green, blue, 1.0f0)
end

"""
    add_soft_triangle!(mesh, a, b, c, color, softness)

A triangle whose edges fade out over `softness` points, half inside the outline and half outside —
the anti-aliasing a mesh does not have. With no `softness`, `add_triangle!`.
"""
function add_soft_triangle!(mesh::TriangleMesh, a::Point2f, b::Point2f, c::Point2f, color::Vec4{Float32}, softness::Float32)
    softness > 0.0f0 || return add_triangle!(mesh, a, b, c, color)
    side_a, side_b, side_c = norm(c - b), norm(a - c), norm(b - a)
    perimeter = side_a + side_b + side_c
    area = abs((b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1])) / 2.0f0
    area > 0.0f0 || return mesh
    # Scaling about the incentre moves all three sides by the same distance.
    center = (side_a * a + side_b * b + side_c * c) / perimeter
    reach = softness / 2.0f0 / (2.0f0 * area / perimeter)
    inner(corner) = center + max(0.0f0, 1.0f0 - reach) * (corner - center)
    outer(corner) = center + (1.0f0 + reach) * (corner - center)
    clear = Vec4{Float32}(color[1], color[2], color[3], 0.0f0)

    add_triangle!(mesh, inner(a), inner(b), inner(c), color)
    for (from, to) in ((a, b), (b, c), (c, a))
        add_quad!(mesh, inner(from), inner(to), outer(to), outer(from), color)
        mesh.colors[end-1] = clear
        mesh.colors[end] = clear
    end
    return mesh
end

"""
    add_arrow!(shafts, heads, origin, tip, color, width, head_size, line_style, softness)

One arrow in screen space: its shaft into `shafts`, stopping where its head begins, and its head into
`heads`.
"""
function add_arrow!(shafts::LineBatch, heads::TriangleMesh, origin::Point2f, tip::Point2f, color::Vec4{Float32},
    width::Float32, head_size::Float32, line_style::LinePattern, softness::Float32)
    arrow_length = norm(tip - origin)
    arrow_length > 0.0f0 || return nothing
    direction = (tip - origin) / arrow_length
    head_length = min(head_size, arrow_length)
    base = tip - head_length * direction
    arrow_length > head_length && add_line!(shafts, Point2f[origin, base], color, width, line_style, BUTT_CAP)
    across = VECTOR_HEAD_RADIUS_FRACTION * head_length * Point2f(-direction[2], direction[1])
    head_length > 0.0f0 && add_soft_triangle!(heads, tip, base + across, base - across, color, softness)
    return nothing
end

"""
The arrows in view, in screen space: their shafts and their heads.
"""
function vector_arrows(element::VectorPlotElement, data_to_screen::D, bounds::Rectangle, softness::Float32) where {D}
    shafts, heads = LineBatch(), TriangleMesh()
    left, bottom = data_to_screen(bounds.x, bounds.y)
    right, top = data_to_screen(bounds.x + bounds.width, bounds.y + bounds.height)
    # How far a head or a wide shaft reaches beyond the line from origin to tip.
    margin = max(element.head_size, element.width) + softness
    for (origin, vector) in zip(element.origins, element.vectors)
        tip = origin + element.scale * vector
        (all(isfinite, origin) && all(isfinite, tip)) || continue
        start = Point2f(data_to_screen(origin[1], origin[2])...)
        stop = Point2f(data_to_screen(tip[1], tip[2])...)
        (max(start[1], stop[1]) + margin >= min(left, right) && min(start[1], stop[1]) - margin <= max(left, right) &&
         max(start[2], stop[2]) + margin >= min(top, bottom) && min(start[2], stop[2]) - margin <= max(top, bottom)) || continue
        add_arrow!(shafts, heads, start, stop, vector_color(element, vector_magnitude(vector)), element.width,
            element.head_size, element.line_style, softness)
    end
    return shafts, heads
end

"""How far an arrowhead's edge fades: none where the reader of a vector file anti-aliases it."""
arrow_softness()::Float32 = vector_output(current_backend()) ? 0.0f0 : anti_aliasing_width_points()

function draw_plot_element_culled(element::VectorPlotElement, data_to_screen::D, transform::PlotTransform,
    projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    shafts, heads = vector_arrows(element, data_to_screen, effective_bounds, arrow_softness())
    draw_lines(current_backend(), shafts, projection_matrix; anti_aliasing_width=style.anti_aliasing_width)
    draw_triangle_mesh(current_backend(), heads, projection_matrix)
    return
end
