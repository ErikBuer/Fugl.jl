# RectanglesPlotElement: filled boxes in data space, each its own colour — a piano roll's notes, a
# schedule's bars. A box is one quad, so a few thousand are a few thousand quads through the stream
# buffer; those wholly out of view are skipped.
struct RectanglesPlotElement <: AbstractPlotElement
    x_min::Vector{Float32}
    x_max::Vector{Float32}
    y_min::Vector{Float32}
    y_max::Vector{Float32}
    colors::Vector{Vec4{Float32}}
    label::String
    muted::Bool
    hovered::Bool
end

"""
    RectanglesPlotElement(x_min, x_max, y_min, y_max, colors; label="", muted=false)

Box `i` fills `x_min[i] … x_max[i]` by `y_min[i] … y_max[i]` in data coordinates, in `colors[i]` — one
colour for all when `colors` is a single colour. Drawn in order, so a later box covers an earlier one.
"""
function RectanglesPlotElement(x_min::AbstractVector{<:Real}, x_max::AbstractVector{<:Real},
    y_min::AbstractVector{<:Real}, y_max::AbstractVector{<:Real}, colors;
    label::String="", muted::Bool=false, hovered::Bool=false)
    n = length(x_min)
    length(x_max) == length(y_min) == length(y_max) == n ||
        throw(DimensionMismatch("every box needs both its x and both its y edges"))
    filled = colors isa Vec4 ? fill(Vec4{Float32}(colors), n) : Vec4{Float32}[Vec4{Float32}(c) for c in colors]
    length(filled) == n || throw(DimensionMismatch("$(length(filled)) colours for $n boxes"))
    return RectanglesPlotElement(float32_data(x_min), float32_data(x_max), float32_data(y_min), float32_data(y_max), filled,
        label, muted, hovered)
end

RectanglesPlotElement(elem::RectanglesPlotElement; colors=elem.colors, label=elem.label, muted=elem.muted,
    hovered=elem.hovered) =
    RectanglesPlotElement(elem.x_min, elem.x_max, elem.y_min, elem.y_max, colors, label, muted, hovered)

toggle_mute(elem::RectanglesPlotElement) = RectanglesPlotElement(elem; muted=(!elem.muted))
toggle_hover(elem::RectanglesPlotElement) = RectanglesPlotElement(elem; hovered=(!elem.hovered))

function get_element_bounds(element::RectanglesPlotElement)::Tuple{Float32,Float32,Float32,Float32}
    isempty(element.x_min) && return (NaN32, NaN32, NaN32, NaN32)
    # One loop, not `minimum`/`maximum`: those reach `reduce_empty` with the operator as a `Function`,
    # which `juliac --trim` refuses, though the vectors are known not to be empty here. `min`/`max`
    # carry a NaN through as they do.
    x_min, x_max = element.x_min[1], element.x_max[1]
    y_min, y_max = element.y_min[1], element.y_max[1]
    for i in 2:length(element.x_min)
        x_min = min(x_min, element.x_min[i])
        x_max = max(x_max, element.x_max[i])
        y_min = min(y_min, element.y_min[i])
        y_max = max(y_max, element.y_max[i])
    end
    return (x_min, x_max, y_min, y_max)
end

function draw_plot_element_culled(element::RectanglesPlotElement, data_to_screen::D, transform::PlotTransform,
    projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    left, right = effective_bounds.x, effective_bounds.x + effective_bounds.width
    bottom, top = effective_bounds.y, effective_bounds.y + effective_bounds.height
    for i in eachindex(element.x_min)
        x0, x1 = max(element.x_min[i], left), min(element.x_max[i], right)
        y0, y1 = max(element.y_min[i], bottom), min(element.y_max[i], top)
        (x0 < x1 && y0 < y1) || continue
        color = element.colors[i]
        element.muted && (color = Vec4f(color[1], color[2], color[3], color[4] * 0.4f0))
        sx0, sy1 = data_to_screen(x0, y1)
        sx1, sy0 = data_to_screen(x1, y0)
        draw_rectangle(current_backend(),
            RectangleCorners(Point2f(sx0, sy1), Point2f(sx0, sy0), Point2f(sx1, sy0), Point2f(sx1, sy1)), color, projection_matrix)
    end
end

function render_legend_sample(element::RectanglesPlotElement, center_x::Float32, center_y::Float32,
    sample_width::Float32, sample_height::Float32, projection_matrix::Mat4{Float32})
    isempty(element.colors) && return
    hx, hy = sample_width * 0.30f0, sample_height * 0.25f0
    draw_rectangle(current_backend(), RectangleCorners(Point2f(center_x - hx, center_y - hy), Point2f(center_x - hx, center_y + hy),
            Point2f(center_x + hx, center_y + hy), Point2f(center_x + hx, center_y - hy)), first(element.colors),
        projection_matrix)
end
