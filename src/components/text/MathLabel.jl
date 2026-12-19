# ── Labels with formulas in them ─────────────────────────────────────────────
#
# One line of prose with `$…$` formulas in it — `"Frequency $f$ [GHz]"`, `"$|S_{21}|^2$ [dB]"` — for
# the places that draw a short string rather than lay out a document: a plot's axis names, a 3D
# plot's, a legend. A label with no formula in it is drawn exactly as `draw_text_anchored` draws it.
# The formulas are found by Markdown's rules (`markdown_math_spans`), so `$5` stays prose and `\$` is
# a dollar sign.

"""The prose and formula spans of a one-line label."""
label_spans(text::AbstractString)::Vector{MarkdownSpan} = markdown_math_spans(String(text), identity)

"""Whether `text` holds a formula: what decides whether a label is laid out piece by piece."""
label_has_math(text::AbstractString)::Bool = occursin('$', text) && any(span -> span.math, label_spans(text))

"""
A label's extent: its width, and how far it reaches above and below its baseline. A plain label's
are `Text`'s — the size above, three tenths of it below — and a formula reaching further adds to them.
"""
struct LabelMetrics
    width::Float32
    ascent::Float32
    descent::Float32
end

label_height(metrics::LabelMetrics)::Float32 = metrics.ascent + metrics.descent

"""A formula in a label: set inline (text style), in em of the label's size."""
label_formula(span::MarkdownSpan)::Math.MathBox = formula_layout(markdown_span_latex(span), get_math_font(), false)

function label_metrics(font::FontHandle, text::AbstractString, size_points::Real)::LabelMetrics
    size = Float32(size_points)
    ascent, descent = size, 0.3f0 * size
    label_has_math(text) || return LabelMetrics(measure_word_width_cached(font, text, size), ascent, descent)
    width = 0.0f0
    for span in label_spans(text)
        if span.math
            box = label_formula(span)
            width += box.width * size
            ascent = max(ascent, (box.height + 0.1f0) * size)
            descent = max(descent, (box.depth + 0.1f0) * size)
        else
            width += measure_word_width_cached(font, span.text, size)
        end
    end
    return LabelMetrics(width, ascent, descent)
end

"""Width of a label as drawn: prose measured in `font`, formulas as they are set."""
label_width(font::FontHandle, text::AbstractString, size_points::Real)::Float32 =
    label_metrics(font, text, size_points).width

"""A label's baseline drawn from `(x, y)` with the given anchors, and its left end."""
function label_origin(metrics::LabelMetrics, x::Float32, y::Float32, anchor_x::Symbol, anchor_y::Symbol)::Tuple{Float32,Float32}
    left = x + calculate_horizontal_offset(0.0f0, metrics.width, anchor_x)
    baseline = anchor_y === :baseline ? y :
               anchor_y === :top ? y + metrics.ascent :
               anchor_y === :bottom ? y - metrics.descent :
               y - label_height(metrics) / 2 + metrics.ascent  # :middle
    return (left, baseline)
end

"""
    draw_label_anchored(font, text, x, y, size_points, projection_matrix, color; anchor_x=:left, anchor_y=:baseline)

`draw_text_anchored` for a label that may hold `\$…\$` formulas: the prose in `font`, each formula
set inline in the math font, on one baseline. The anchors mean what they mean there; a label with no
formula is handed to `draw_text_anchored` as it is.
"""
function draw_label_anchored(font::FontHandle, text::AbstractString, x::Float32, y::Float32, size_points::Real,
    projection_matrix::Mat4{Float32}, color::Vec4{Float32}; anchor_x::Symbol=:left, anchor_y::Symbol=:baseline,
    clip_bounds_points::Union{Rectangle,Nothing}=nothing)
    if !label_has_math(text)
        return draw_text_anchored(font, text, x, y, size_points, projection_matrix, color;
            anchor_x, anchor_y, clip_bounds_points)
    end
    metrics = label_metrics(font, text, size_points)
    pen, baseline = label_origin(metrics, x, y, anchor_x, anchor_y)
    for span in label_spans(text)
        if span.math
            box = label_formula(span)
            draw_formula(box, get_math_font(), pen, baseline, size_points, color, FORMULA_ERROR_COLOR,
                projection_matrix; clip_bounds_points)
            pen += box.width * Float32(size_points)
        else
            draw_text(font, span.text, pen, baseline, size_points, projection_matrix, color; clip_bounds_points)
            pen += measure_word_width_cached(font, span.text, size_points)
        end
    end
end

# ── The view ─────────────────────────────────────────────────────────────────

struct MathLabelView <: AbstractView
    text::String
    style::TextStyle
    horizontal_align::Symbol
end

"""
    MathLabel(text; style=TextStyle(), horizontal_align=:center)

One line of prose with `\$…\$` formulas in it — `MathLabel("Gain \$G = |S_{21}|^2\$ [dB]")` — the
prose in `style`'s font, the formulas in the math font, both at its size and in its colour. Its
height is a line of text unless a formula reaches further. It does not wrap.
"""
MathLabel(text::AbstractString; style::TextStyle=TextStyle(), horizontal_align::Symbol=:center) =
    MathLabelView(String(text), style, horizontal_align)

label_metrics(view::MathLabelView)::LabelMetrics = label_metrics(get_font(view.style), view.text, view.style.size_points)

function measure(view::MathLabelView)::Tuple{Float32,Float32}
    metrics = label_metrics(view)
    return (metrics.width + 2.0f0, label_height(metrics) + 2.0f0)
end

measure_width(view::MathLabelView, ::Float32)::Float32 = measure(view)[1]
measure_height(view::MathLabelView, ::Float32)::Float32 = measure(view)[2]
preferred_width(::MathLabelView)::Bool = true
preferred_height(::MathLabelView)::Bool = true
apply_layout(::MathLabelView, x::Float32, y::Float32, width::Float32, height::Float32) = (x, y, width, height)

function interpret_view(view::MathLabelView, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32}, ::Point2f, ::Size)
    anchor_x = view.horizontal_align === :left ? x : view.horizontal_align === :right ? x + width : x + width / 2
    draw_label_anchored(get_font(view.style), view.text, anchor_x, y + height / 2, view.style.size_points,
        projection_matrix, view.style.color; anchor_x=view.horizontal_align, anchor_y=:middle,
        clip_bounds_points=Rectangle(x, y, width, height))
end
