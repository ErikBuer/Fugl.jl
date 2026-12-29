# ── Formulas: LaTeX mathematics set by `Fugl.Math`, drawn with Fugl's primitives ──
#
# `Math` parses and lays a formula out in em; this file measures it in a real font and draws the
# result — glyphs as text, a fraction's bar and the stretchy pieces (radicals, tall brackets,
# accents) as anti-aliased lines. Nothing here touches GL, so the vector backends export a formula
# as text and paths.

"""A `Math.MathFont` answered from a Fugl font, as its glyphs are drawn, or from the stub."""
struct FuglMathFont <: Math.MathFont
    font::FontHandle
end

"""Glyph extents per em, by (font, character): `(advance, ascent, descent)` as drawn."""
const MATH_GLYPH_EXTENTS = Dict{Tuple{UInt,Char},NTuple{3,Float32}}()

"""
A glyph's extent per em from one rendering at `REFERENCE_METRIC_SIZE` — what is drawn, not what
the font's unscaled outline metrics say: JuliaMono's `∑` is drawn from the baseline up, while its
unscaled metrics put a fifth of it below, which set display limits against the sign.
"""
function Math.glyph_extent(math_font::FuglMathFont, c::Char)::NTuple{3,Float32}
    font = math_font.font
    font isa StubFont && return Math.glyph_extent(Math.ApproximateMathFont(), c)
    key = (get_font_hash(font), c)
    cached = get(MATH_GLYPH_EXTENTS, key, nothing)
    cached === nothing || return cached
    bitmap, extent = render_glyph(font, c, REFERENCE_METRIC_SIZE)
    per_em = 1.0f0 / REFERENCE_METRIC_SIZE
    top = Float32(extent.horizontal_bearing[2]) * per_em
    ink_height = size(bitmap, 2) * per_em
    measured = (Float32(extent.advance[1]) * per_em, ink_height > 0 ? top : 0.0f0,
        ink_height > 0 ? ink_height - top : 0.0f0)
    MATH_GLYPH_EXTENTS[key] = measured
    return measured
end

Math.has_glyph(math_font::FuglMathFont, c::Char)::Bool =
    math_font.font isa StubFont || Abstraction.glyph_index(math_font.font, c) != 0

Math.math_constants(math_font::FuglMathFont) =
    math_font.font isa StubFont ? Math.math_constants(Math.ApproximateMathFont()) :
    invoke(Math.math_constants, Tuple{Math.MathFont}, math_font)

"""
Laid-out formulas by (source, font, display), in em — so one layout serves every size it is drawn
at. Markdown measures each line several times a frame; a screenful of formulas is a few dozen, so
the cache is simply emptied when it grows past that.
"""
const FORMULA_LAYOUT_CACHE = Dict{Tuple{String,UInt,Bool},Math.MathBox}()
const FORMULA_LAYOUT_CACHE_LIMIT = 256

"""`latex` parsed and laid out in `font`, in em; from the cache when it was laid out before."""
function formula_layout(latex::AbstractString, font::FontHandle, display::Bool)::Math.MathBox
    # Looked up as given — a `SubString` hashes and compares as the `String` it equals — and copied
    # only to be kept: a Markdown formula's source is a piece of its span's text, asked for every frame.
    cached = get(FORMULA_LAYOUT_CACHE, (latex, get_font_hash(font), display), nothing)
    cached === nothing || return cached
    length(FORMULA_LAYOUT_CACHE) >= FORMULA_LAYOUT_CACHE_LIMIT && empty!(FORMULA_LAYOUT_CACHE)
    box = Math.layout_math(Math.parse_latex(latex), FuglMathFont(font); display)
    FORMULA_LAYOUT_CACHE[(String(latex), get_font_hash(font), display)] = box
    return box
end

# One `String` per character drawn in a formula, kept: `draw_text` takes a string, and a formula's
# glyphs are characters, drawn every frame.
const FORMULA_CHAR_STRINGS = Dict{Char,String}()

formula_char_string(char::Char)::String = get!(() -> string(char), FORMULA_CHAR_STRINGS, char)

"""
Draw a laid-out formula with its baseline's left end at `(x, baseline)`, one em being
`size_points`. Glyphs of source the parser could not read are drawn in `error_color`.
"""
function draw_formula(box::Math.MathBox, font::FontHandle, x::Float32, baseline::Float32, size_points::Real,
    color::Vec4{Float32}, error_color::Vec4{Float32}, projection_matrix::Mat4{Float32};
    clip_bounds_points::Union{Nothing,Rectangle}=nothing)
    size = Float32(size_points)
    paint(item_color) = item_color === nothing ? color : Vec4{Float32}(item_color...)
    for glyph in box.glyphs
        draw_text(font, formula_char_string(glyph.char), x + glyph.x * size, baseline + glyph.y * size, size * glyph.scale,
            projection_matrix, glyph.error ? error_color : paint(glyph.color); clip_bounds_points)
    end
    # Rules are rectangles on whole device pixels, at least one tall: a bar that straddled two rows
    # of pixels would be drawn as two grey ones.
    pixel = 1.0f0 / render_scale()
    snap(v) = round(v / pixel) * pixel
    for rule in box.rules
        top = snap(baseline + rule.y * size)
        bar_height = max(snap(rule.height * size), pixel)
        left = x + rule.x * size
        draw_rectangle(current_backend(), generate_rectangle_vertices(left, top, rule.width * size, bar_height),
            paint(rule.color), projection_matrix)
    end
    for stroke in box.strokes
        draw_formula_stroke(stroke, x, baseline, size, paint(stroke.color), projection_matrix)
    end
end

"""
A stroke of a formula. A vector backend gets the polyline, and joins it as its format does. On
screen each segment is its own quad, ending square where it meets the next — which would notch
every corner of a bracket — so each runs on by half the width into its neighbour; and the line
shader fades an edge inside the quad, so the stroke is widened by half that fade to keep its weight.
"""
function draw_formula_stroke(stroke::Math.MathStroke, x::Float32, baseline::Float32, size::Float32,
    color::Vec4{Float32}, projection_matrix::Mat4{Float32})
    # Both vectors are pooled: every line draw copies its points before it returns.
    points = take_scratch!(POINT2F_SCRATCH)
    for (px, py) in stroke.points
        push!(points, Point2f(x + px * size, baseline + py * size))
    end
    backend = current_backend()
    if vector_output(backend)
        draw_line(backend, points, color, stroke.width * size, SOLID, projection_matrix)
    else
        width = max(stroke.width * size, 1.0f0 / render_scale()) + anti_aliasing_width_points() / 2
        if length(points) == 2
            draw_line(backend, points, color, width, SOLID, projection_matrix)
        else
            # Segment by segment, into the same flat batch as `draw_lines` would put them.
            segment = take_scratch!(POINT2F_SCRATCH)
            for k in 1:(length(points)-1)
                a, b = points[k], points[k+1]
                direction = b - a
                span = norm(direction)
                span > 0 || continue
                reach = direction / span * (width / 2)
                empty!(segment)
                push!(segment, k > 1 ? a - reach : a, k < length(points) - 1 ? b + reach : b)
                draw_line(backend, segment, color, width, SOLID, projection_matrix)
            end
            give_back_scratch!(POINT2F_SCRATCH, segment)
        end
    end
    give_back_scratch!(POINT2F_SCRATCH, points)
    return nothing
end

# ── The view ─────────────────────────────────────────────────────────────────

"""What source the parser could not read is drawn in, unless a style says otherwise."""
const FORMULA_ERROR_COLOR = Vec4{Float32}(0.85f0, 0.2f0, 0.2f0, 1.0f0)

struct FormulaStyle
    text_style::TextStyle          # The font, the size of an em and the colour
    error_color::Vec4{Float32}     # Source the parser could not read
    padding::Float32               # Around the formula's ink box
end

"""
    FormulaStyle(; text_style, error_color, padding=2)

`text_style` gives the font (the math font, `MATH_FONT_PATH`, by default), the size of an em and
the colour; `error_color` is what an unknown command is drawn in.
"""
FormulaStyle(;
    text_style=TextStyle(font_cache_key=MATH_FONT_CACHE_KEY, size_points=18),
    error_color=FORMULA_ERROR_COLOR,
    padding=2.0f0,
) = FormulaStyle(text_style, Vec4{Float32}(error_color), Float32(padding))

struct FormulaView <: AbstractView
    latex::String
    style::FormulaStyle
    display::Bool
    horizontal_align::Symbol
    vertical_align::Symbol
end

"""
    Formula(latex; style=FormulaStyle(), display=true, horizontal_align=:center, vertical_align=:middle)

A LaTeX formula, typeset: `Formula(raw"\\frac{-b \\pm \\sqrt{b^2-4ac}}{2a}")`. `latex` is the math
itself, without `\$`. `display` sets it as a display — fractions full size, limits above and below
`∑` — rather than as inside a line of text.

What is read: letters (italic), digits and operators spaced as TeX spaces them; `^` and `_`;
`\\frac`, `\\binom`, `\\sqrt[n]{}`; `\\left( … \\middle| … \\right)` and `\\big(`…`\\Bigg(`; Greek,
relations, arrows and the usual symbols; `\\sum`, `\\int` and the other large operators,
`\\lim`, `\\sin`, `\\operatorname{}`; `\\text{}`, `\\mathbf`, `\\mathbb`, `\\mathcal`,
`\\mathrm`, `\\boldsymbol`; accents (`\\hat`, `\\vec`, `\\bar`, `\\dot`, `\\tilde`,
`\\overline`, `\\overbrace` …); `matrix`, `pmatrix`, `bmatrix`, `vmatrix`, `cases`, `aligned`,
`array`; spacing commands; `\\color`. A command that is not read is drawn as written, in the
style's `error_color`, and the rest of the formula is set around it.
"""
Formula(latex::AbstractString; style=FormulaStyle(), display::Bool=true, horizontal_align::Symbol=:center,
    vertical_align::Symbol=:middle) = FormulaView(String(latex), style, display, horizontal_align, vertical_align)

formula_font(view::FormulaView)::FontHandle = get_font(view.style.text_style)
formula_box(view::FormulaView)::Math.MathBox = formula_layout(view.latex, formula_font(view), view.display)

function measure(view::FormulaView)::Tuple{Float32,Float32}
    box = formula_box(view)
    size = view.style.text_style.size_points
    padding = view.style.padding
    return (box.width * size + 2padding, (box.height + box.depth) * size + 2padding)
end

measure_width(view::FormulaView, ::Float32)::Float32 = measure(view)[1]
measure_height(view::FormulaView, ::Float32)::Float32 = measure(view)[2]
preferred_width(::FormulaView)::Bool = true
preferred_height(::FormulaView)::Bool = true

apply_layout(::FormulaView, x::Float32, y::Float32, width::Float32, height::Float32) = (x, y, width, height)

function interpret_view(view::FormulaView, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32}, ::Point2f, ::Size)
    font = formula_font(view)
    box = formula_layout(view.latex, font, view.display)
    style = view.style
    size = style.text_style.size_points
    padding = style.padding
    ink_width = box.width * size
    ink_height = (box.height + box.depth) * size
    left = x + padding + calculate_horizontal_offset(width - 2padding, ink_width, view.horizontal_align)
    top = y + padding + (view.vertical_align === :top ? 0.0f0 :
                         view.vertical_align === :bottom ? height - 2padding - ink_height :
                         (height - 2padding - ink_height) / 2)
    draw_formula(box, font, left, top + box.height * size, size, style.text_style.color, style.error_color,
        projection_matrix; clip_bounds_points=Rectangle(x, y, width, height))
end
