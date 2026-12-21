# ── What a laid-out formula is ───────────────────────────────────────────────
#
# Everything is in em of the formula's size, from the left end of the box on its baseline, y
# down (screen space). A box's glyphs, rules and strokes are what draws it; nesting a box in
# another copies them shifted, so the formula ends as one flat list to draw.

"""A colour of its own (`\\color`), or `nothing` for the formula's."""
const MathColor = Union{Nothing,NTuple{4,Float32}}

"""One glyph: `char` with its origin at `(x, y)` (the baseline), drawn at `scale` em."""
struct MathGlyph
    char::Char
    x::Float32
    y::Float32
    scale::Float32
    color::MathColor
    error::Bool  # Source the parser could not read: drawn in the error colour
end

"""A filled rectangle — a fraction's bar — its top left corner at `(x, y)`."""
struct MathRule
    x::Float32
    y::Float32
    width::Float32
    height::Float32
    color::MathColor
end

"""A line through `points`, `width` thick — the strokes of a radical, a bracket, an accent."""
struct MathStroke
    points::Vector{NTuple{2,Float32}}
    width::Float32
    color::MathColor
end

"""
A laid-out formula or part of one: `width` across, `height` above the baseline and `depth`
below it, and what draws it.
"""
struct MathBox
    width::Float32
    height::Float32
    depth::Float32
    glyphs::Vector{MathGlyph}
    rules::Vector{MathRule}
    strokes::Vector{MathStroke}
end

empty_box(width::Real=0) = MathBox(Float32(width), 0.0f0, 0.0f0, MathGlyph[], MathRule[], MathStroke[])

"""Copy `source`'s drawing into `glyphs`, `rules` and `strokes`, its origin moved to `(dx, dy)`."""
function append_shifted!(glyphs::Vector{MathGlyph}, rules::Vector{MathRule}, strokes::Vector{MathStroke},
    source::MathBox, dx::Real, dy::Real)
    dx, dy = Float32(dx), Float32(dy)
    for g in source.glyphs
        push!(glyphs, MathGlyph(g.char, g.x + dx, g.y + dy, g.scale, g.color, g.error))
    end
    for r in source.rules
        push!(rules, MathRule(r.x + dx, r.y + dy, r.width, r.height, r.color))
    end
    for s in source.strokes
        push!(strokes, MathStroke(NTuple{2,Float32}[(x + dx, y + dy) for (x, y) in s.points], s.width, s.color))
    end
end

"""A box built from pieces: each `(box, dx, dy)` placed, the extent given."""
function combine(pieces, width::Real, height::Real, depth::Real)::MathBox
    glyphs, rules, strokes = MathGlyph[], MathRule[], MathStroke[]
    for (box, dx, dy) in pieces
        append_shifted!(glyphs, rules, strokes, box, dx, dy)
    end
    return MathBox(Float32(width), Float32(height), Float32(depth), glyphs, rules, strokes)
end

"""
A box's own extent from what it holds, for pieces placed by offset: the farthest any of them
reaches above and below the baseline.
"""
function vertical_extent(pieces)::Tuple{Float32,Float32}
    height = depth = 0.0f0
    for (box, _, dy) in pieces
        height = max(height, box.height - dy)
        depth = max(depth, box.depth + dy)
    end
    return (height, depth)
end

# ── Styles ───────────────────────────────────────────────────────────────────

"""
How a part of a formula is set: its TeX style (`:display`, `:text`, `:script`, `:scriptscript`),
whether it is cramped (superscripts lower — under a bar, in a radical, in a subscript), and the
colour it is drawn in.
"""
struct MathContext
    font::MathFont
    constants::MathConstants
    style::Symbol
    cramped::Bool
    color::MathColor
end

style_scale(style::Symbol)::Float32 = style === :script ? 0.7f0 : style === :scriptscript ? 0.5f0 : 1.0f0
scale(ctx::MathContext)::Float32 = style_scale(ctx.style)

with_style(ctx::MathContext, style::Symbol, cramped::Bool=ctx.cramped) =
    MathContext(ctx.font, ctx.constants, style, cramped, ctx.color)

script_style(style::Symbol)::Symbol = style in (:display, :text) ? :script : :scriptscript
fraction_style(style::Symbol)::Symbol = style === :display ? :text : script_style(style)

superscript_context(ctx::MathContext) = with_style(ctx, script_style(ctx.style))
subscript_context(ctx::MathContext) = with_style(ctx, script_style(ctx.style), true)

"""The smaller of two styles: a matrix inside a superscript stays script-sized."""
smaller_style(a::Symbol, b::Symbol)::Symbol = style_rank(a) >= style_rank(b) ? a : b
style_rank(style::Symbol)::Int = style === :display ? 0 : style === :text ? 1 : style === :script ? 2 : 3

# ── Spacing between atoms (The TeXbook, chapter 18) ──────────────────────────

"""
The space between two atoms, by the class of the left one (rows) and the right one (columns):
1 thin, 2 medium, 3 thick, negative only in display and text style (none in scripts).
"""
const MATH_SPACING = Int8[
    # ORD OP BIN REL OPEN CLOSE PUNCT INNER
    0 1 -2 -3 0 0 0 -1   # ORD
    1 1 0 -3 0 0 0 -1   # OP
    -2 -2 0 0 -2 0 0 -2  # BIN
    -3 -3 0 0 -3 0 0 -3  # REL
    0 0 0 0 0 0 0 0      # OPEN
    0 1 -2 -3 0 0 0 -1   # CLOSE
    -1 -1 0 -1 -1 -1 -1 -1  # PUNCT
    -1 1 -2 -3 -1 0 -1 -1   # INNER
]

const MATH_SPACE_MU = (3.0f0, 4.0f0, 5.0f0)  # thin, medium, thick, in mu (1/18 em)

function atom_space(left::AtomClass, right::AtomClass, ctx::MathContext)::Float32
    code = MATH_SPACING[Int(left)+1, Int(right)+1]
    code == 0 && return 0.0f0
    code < 0 && ctx.style in (:script, :scriptscript) && return 0.0f0
    return MATH_SPACE_MU[abs(code)] / 18 * scale(ctx)
end

"""
The class `node` takes part in spacing as (`atom_class_node`, by its type), or `nothing` for one
that does not (a space).
"""
@noinline atom_class(@nospecialize(node::MathNode))::Union{Nothing,AtomClass} = as_node_type(atom_class_node, node)

atom_class_node(node::MathSymbol)::Union{Nothing,AtomClass} = node.class
atom_class_node(::MathOperator) = OP
atom_class_node(node::MathScripts) = something(atom_class(node.base), ORD)
atom_class_node(::MathFraction) = INNER
atom_class_node(::MathDelimited) = INNER
atom_class_node(node::MathBigDelimiter) = node.class
atom_class_node(::MathSpace) = nothing
atom_class_node(::MathMiddle) = REL
atom_class_node(node::MathColored) = atom_class(node.body)
atom_class_node(::MathNode) = ORD

"""
A row's classes after TeX's rule for binary operators: a `+` with nothing to operate on — first,
or after an operator, a relation, an opening or punctuation — is ordinary, as is one before a
relation, a closing or punctuation. That is what makes `-x` and `(-1)` tight.
"""
function resolve_classes(classes::Vector{Union{Nothing,AtomClass}})::Vector{Union{Nothing,AtomClass}}
    resolved = copy(classes)
    previous = 0  # Index of the last classed atom
    for (k, class) in enumerate(resolved)
        class === nothing && continue
        if class === BIN && (previous == 0 || resolved[previous] in (BIN, OP, REL, OPEN, PUNCT))
            resolved[k] = ORD
        end
        if resolved[k] in (REL, CLOSE, PUNCT) && previous > 0 && resolved[previous] === BIN
            resolved[previous] = ORD
        end
        previous = k
    end
    previous > 0 && resolved[previous] === BIN && (resolved[previous] = ORD)
    return resolved
end

# ── Entry point ──────────────────────────────────────────────────────────────

"""
    layout_math(node, font::MathFont; display=true)::MathBox

Lay out a parsed formula: a box in em, from its left end on its baseline, y down. `display` sets
it as a display (fractions full size, limits above and below) rather than inline in text.
"""
function layout_math(node::MathNode, font::MathFont; display::Bool=true)::MathBox
    ctx = MathContext(font, math_constants(font), display ? :display : :text, false, nothing)
    return layout(node, ctx)
end

layout_math(source::AbstractString, font::MathFont; display::Bool=true)::MathBox =
    layout_math(parse_latex(source), font; display)

"""
    layout(node, ctx) -> MathBox

`node` laid out in `ctx`, by the method of `layout_node` for its type. Compiled once, for any
node: the layout recurses through it, and a recursion through differently specialized copies is
one inference cuts short, leaving the inner call dynamic.
"""
@noinline layout(@nospecialize(node::MathNode), ctx::MathContext)::MathBox = as_node_type(n -> layout_node(n, ctx), node)

# ── Rows ─────────────────────────────────────────────────────────────────────

layout_node(node::MathRow, ctx::MathContext)::MathBox = layout_row(node.items, ctx)

function layout_row(items::Vector{MathNode}, ctx::MathContext)::MathBox
    isempty(items) && return empty_box()
    length(items) == 1 && !(items[1] isa MathSymbol && items[1].class === BIN) && return layout(items[1], ctx)
    boxes = MathBox[layout(item, ctx) for item in items]
    classes = resolve_classes(Union{Nothing,AtomClass}[atom_class(item) for item in items])
    pieces = Tuple{MathBox,Float32,Float32}[]
    x = 0.0f0
    previous = nothing
    for (box, class) in zip(boxes, classes)
        if class !== nothing
            previous === nothing || (x += atom_space(previous, class, ctx))
            previous = class
        end
        push!(pieces, (box, x, 0.0f0))
        x += box.width
    end
    height, depth = vertical_extent(pieces)
    return combine(pieces, x, height, depth)
end

layout_node(node::MathStyleChange, ctx::MathContext)::MathBox = layout(node.body, with_style(ctx, node.style))

layout_node(node::MathColored, ctx::MathContext)::MathBox =
    layout(node.body, MathContext(ctx.font, ctx.constants, ctx.style, ctx.cramped, node.color))

layout_node(node::MathSpace, ctx::MathContext)::MathBox = empty_box(node.width * scale(ctx))

# ── Characters and text ──────────────────────────────────────────────────────

"""`c` in alphabet `variant`, if the font draws it there, else `c` as it is."""
function styled_char(font::MathFont, c::Char, variant::Symbol)::Char
    styled = math_alphabet_char(c, variant)
    return styled != c && has_glyph(font, styled) ? styled : c
end

"""One glyph at `glyph_scale` em, moved down by `shift` (up when negative)."""
function glyph_box(ctx::MathContext, c::Char, glyph_scale::Float32; shift::Float32=0.0f0, error::Bool=false)::MathBox
    advance, ascent, descent = glyph_extent(ctx.font, c)
    return MathBox(advance * glyph_scale, ascent * glyph_scale - shift, descent * glyph_scale + shift,
        [MathGlyph(c, 0.0f0, shift, glyph_scale, ctx.color, error)], MathRule[], MathStroke[])
end

layout_node(node::MathSymbol, ctx::MathContext)::MathBox = glyph_box(ctx, styled_char(ctx.font, node.char, node.variant), scale(ctx))

layout_node(node::MathText, ctx::MathContext)::MathBox = text_box(ctx, node.text, node.variant)

layout_node(node::MathError, ctx::MathContext)::MathBox = text_box(ctx, node.text, :rm; error=true)

function text_box(ctx::MathContext, text::AbstractString, variant::Symbol; error::Bool=false)::MathBox
    s = scale(ctx)
    glyphs = MathGlyph[]
    x = height = depth = 0.0f0
    for c in text
        styled = variant === :rm ? c : styled_char(ctx.font, c, variant)
        advance, ascent, descent = glyph_extent(ctx.font, styled)
        c == ' ' || push!(glyphs, MathGlyph(styled, x, 0.0f0, s, ctx.color, error))
        height = max(height, ascent * s)
        depth = max(depth, descent * s)
        x += advance * s
    end
    return MathBox(x, height, depth, glyphs, MathRule[], MathStroke[])
end

# ── Large operators and scripts ──────────────────────────────────────────────

"""How much larger a large operator is drawn in display style."""
display_operator_scale(c::Char)::Float32 = is_integral(c) ? 1.6f0 : 1.4f0

function layout_node(node::MathOperator, ctx::MathContext)::MathBox
    s = scale(ctx)
    node.body isa MathText && return text_box(ctx, node.body.text, :rm)
    c = node.body.char
    glyph_scale = node.large && ctx.style === :display ? s * display_operator_scale(c) : s
    _, ascent, descent = glyph_extent(ctx.font, c)
    # Centred on the axis, as TeX centres every large operator.
    centre = (ascent - descent) / 2 * glyph_scale
    return glyph_box(ctx, c, glyph_scale; shift=centre - ctx.constants.axis_height * s)
end

"""Whether an operator's scripts go above and below it here."""
function takes_limits(node::MathNode, ctx::MathContext)::Bool
    node isa MathAccent && return node.kind in (:overbrace, :underbrace)
    node isa MathOperator || return false
    node.limits === :limits && return true
    node.limits === :nolimits && return false
    body = node.body
    body isa MathSymbol && is_integral(body.char) && return false
    return ctx.style === :display
end

function layout_node(node::MathScripts, ctx::MathContext)::MathBox
    base = layout(node.base, ctx)
    sup = node.sup === nothing ? nothing : layout(node.sup, superscript_context(ctx))
    sub = node.sub === nothing ? nothing : layout(node.sub, subscript_context(ctx))
    takes_limits(node.base, ctx) && return stack_limits(base, sup, sub, ctx)
    return attach_scripts(node.base, base, sup, sub, ctx)
end

"""Scripts above and below a base — a display `∑`, a `lim`, an `\\overbrace` — centred on it."""
function stack_limits(base::MathBox, sup, sub, ctx::MathContext)::MathBox
    s = scale(ctx)
    width = max(base.width, sup === nothing ? 0.0f0 : sup.width, sub === nothing ? 0.0f0 : sub.width)
    pieces = Tuple{MathBox,Float32,Float32}[(base, (width - base.width) / 2, 0.0f0)]
    height, depth = base.height, base.depth
    if sup !== nothing
        rise = base.height + max(0.111f0 * s + sup.depth, 0.2f0 * s)
        push!(pieces, (sup, (width - sup.width) / 2, -rise))
        height = rise + sup.height + 0.1f0 * s
    end
    if sub !== nothing
        drop = base.depth + max(0.167f0 * s + sub.height, 0.6f0 * s)
        push!(pieces, (sub, (width - sub.width) / 2, drop))
        depth = drop + sub.depth + 0.1f0 * s
    end
    return combine(pieces, width, height, depth)
end

"""A base of one character: its scripts are placed from the font's numbers, not its own extent."""
is_character_base(node::MathNode)::Bool = node isa MathSymbol

"""How far an italic letter's superscript moves right, so it clears the letter's slant."""
function italic_correction(node::MathNode, ctx::MathContext)::Float32
    node isa MathSymbol || return 0.0f0
    (is_math_letter(node.char) || is_small_greek(node.char)) && node.variant in (:normal, :it, :bfit) ||
        return 0.0f0
    return 0.06f0 * scale(ctx)
end

"""Superscript and subscript beside a base, by The TeXbook's rule 18."""
function attach_scripts(@nospecialize(base_node::MathNode), base::MathBox, sup, sub, ctx::MathContext)::MathBox
    s = scale(ctx)
    k = ctx.constants
    script_scale = style_scale(script_style(ctx.style))
    character = is_character_base(base_node)
    u = character ? 0.0f0 : base.height - 0.386f0 * script_scale
    v = character ? 0.0f0 : base.depth + 0.05f0 * script_scale
    θ = k.rule_thickness * s
    if base_node isa MathOperator && base_node.body isa MathSymbol && is_integral(base_node.body.char)
        u = max(u, base.height - 0.3f0 * s)
        v = max(v, base.depth - 0.1f0 * s)
    end
    if sub === nothing
        p = ctx.style === :display ? 0.413f0 : ctx.cramped ? 0.289f0 : 0.363f0
        u = max(u, p * s, sup.depth + k.x_height * s / 4)
    elseif sup === nothing
        v = max(v, 0.15f0 * s, sub.height - 0.8f0 * k.x_height * s)
    else
        p = ctx.style === :display ? 0.413f0 : ctx.cramped ? 0.289f0 : 0.363f0
        u = max(u, p * s, sup.depth + k.x_height * s / 4)
        v = max(v, 0.247f0 * s)
        if (u - sup.depth) - (sub.height - v) < 4θ
            v = 4θ - u + sup.depth + sub.height
            ψ = 0.8f0 * k.x_height * s - (u - sup.depth)
            if ψ > 0
                u += ψ
                v -= ψ
            end
        end
    end
    sup_x = base.width + italic_correction(base_node, ctx)
    if base_node isa MathOperator && base_node.body isa MathSymbol && is_integral(base_node.body.char)
        sup_x += 0.08f0 * base.height  # The integral leans: its top is further right
    end
    sub_x = base.width
    pieces = Tuple{MathBox,Float32,Float32}[(base, 0.0f0, 0.0f0)]
    width = base.width
    if sup !== nothing
        push!(pieces, (sup, sup_x, -u))
        width = max(width, sup_x + sup.width)
    end
    if sub !== nothing
        push!(pieces, (sub, sub_x, v))
        width = max(width, sub_x + sub.width)
    end
    height, depth = vertical_extent(pieces)
    return combine(pieces, width + 0.05f0 * s, height, depth)  # \scriptspace
end

# ── Fractions ────────────────────────────────────────────────────────────────

function layout_node(node::MathFraction, ctx::MathContext)::MathBox
    style = node.style === :display ? :display : node.style === :text ? smaller_style(:text, ctx.style) : ctx.style
    outer = with_style(ctx, style)
    s = scale(outer)
    k = ctx.constants
    numerator = layout(node.numerator, with_style(outer, fraction_style(style)))
    denominator = layout(node.denominator, with_style(outer, fraction_style(style), true))
    θ = k.rule_thickness * s
    a = k.axis_height * s
    display = style === :display
    u = (display ? 0.677f0 : node.rule ? 0.394f0 : 0.444f0) * s
    v = (display ? 0.686f0 : 0.345f0) * s
    if node.rule
        φ = display ? 3θ : θ
        gap_above = (u - numerator.depth) - (a + θ / 2)
        gap_above < φ && (u += φ - gap_above)
        gap_below = (a - θ / 2) - (denominator.height - v)
        gap_below < φ && (v += φ - gap_below)
    else
        φ = display ? 7θ : 3θ
        ψ = (u - numerator.depth) - (denominator.height - v)
        if ψ < φ
            u += (φ - ψ) / 2
            v += (φ - ψ) / 2
        end
    end
    pad = 0.12f0 * s  # \nulldelimiterspace either side
    inner = max(numerator.width, denominator.width)
    width = inner + 2pad
    pieces = Tuple{MathBox,Float32,Float32}[
        (numerator, pad + (inner - numerator.width) / 2, -u),
        (denominator, pad + (inner - denominator.width) / 2, v),
    ]
    box = combine(pieces, width, u + numerator.height, v + denominator.depth)
    node.rule && push!(box.rules, MathRule(pad / 2, -a - θ / 2, width - pad, θ, ctx.color))
    node.left == '\0' && node.right == '\0' && return box
    return wrap_delimiters(node.left, box, node.right, outer)
end

# ── Delimiters ───────────────────────────────────────────────────────────────

"""
The size, top to bottom, a delimiter must have around content reaching `height` above the
baseline and `depth` below: TeX's rule, at least 90 % of twice the content's farther reach from the
axis and no more than half an em short of it.
"""
function delimiter_size(height::Real, depth::Real, ctx::MathContext)::Float32
    a = ctx.constants.axis_height * scale(ctx)
    δ = max(height - a, depth + a)
    return Float32(max(2δ * 0.901f0, 2δ - 0.5f0 * scale(ctx)))
end

"""`box` between delimiters grown to its size."""
function wrap_delimiters(left::Char, box::MathBox, right::Char, ctx::MathContext)::MathBox
    size = delimiter_size(box.height, box.depth, ctx)
    left_box = delimiter_box(left, size, ctx)
    right_box = delimiter_box(right, size, ctx)
    pieces = [(left_box, 0.0f0, 0.0f0), (box, left_box.width, 0.0f0), (right_box, left_box.width + box.width, 0.0f0)]
    height, depth = vertical_extent(pieces)
    return combine(pieces, left_box.width + box.width + right_box.width, height, depth)
end

function layout_node(node::MathDelimited, ctx::MathContext)::MathBox
    # The body is cut at each `\middle`, so every delimiter can be sized to the whole.
    segments = Vector{MathNode}[MathNode[]]
    middles = Char[]
    for item in node.body.items
        if item isa MathMiddle
            push!(middles, item.char)
            push!(segments, MathNode[])
        else
            push!(segments[end], item)
        end
    end
    boxes = MathBox[layout_row(segment, ctx) for segment in segments]
    height = maximum(b -> b.height, boxes)
    depth = maximum(b -> b.depth, boxes)
    size = delimiter_size(height, depth, ctx)
    s = scale(ctx)
    pieces = Tuple{MathBox,Float32,Float32}[]
    x = 0.0f0
    left = delimiter_box(node.left, size, ctx)
    push!(pieces, (left, x, 0.0f0))
    x += left.width
    for (k, box) in enumerate(boxes)
        if k > 1
            middle = delimiter_box(middles[k-1], size, ctx)
            x += 4 / 18 * s
            push!(pieces, (middle, x, 0.0f0))
            x += middle.width + 4 / 18 * s
        end
        push!(pieces, (box, x, 0.0f0))
        x += box.width
    end
    right = delimiter_box(node.right, size, ctx)
    push!(pieces, (right, x, 0.0f0))
    x += right.width
    height, depth = vertical_extent(pieces)
    return combine(pieces, x, height, depth)
end

layout_node(node::MathMiddle, ctx::MathContext)::MathBox = delimiter_box(node.char, 0.0f0, ctx)

"""`\\big` … `\\Bigg`: 1.2, 1.8, 2.4 and 3 em."""
layout_node(node::MathBigDelimiter, ctx::MathContext)::MathBox =
    delimiter_box(node.char, (0.6f0 + 0.6f0 * node.size) * scale(ctx), ctx; force_size=true)

"""Delimiters drawn as strokes when the font's glyph is too small for them."""
const STRETCHY_DELIMITERS = Set{Char}(['(', ')', '[', ']', '{', '}', '|', '‖', '⟨', '⟩', '⌊', '⌋', '⌈', '⌉', '/', '\\'])

"""
A delimiter at least `size` em from top to bottom, centred on the axis. The font's own glyph where
it is tall enough; otherwise strokes drawn to the size (`delimiter_strokes`), so a bracket around a
matrix or a tall fraction is one clean shape at any height, in vector exports too.
"""
function delimiter_box(c::Char, size::Float32, ctx::MathContext; force_size::Bool=false)::MathBox
    s = scale(ctx)
    c == '\0' && return empty_box(0.12f0 * s)
    _, ascent, descent = glyph_extent(ctx.font, c)
    natural = (ascent + descent) * s
    if (size <= natural * 1.02f0 && !force_size) || !(c in STRETCHY_DELIMITERS)
        glyph_scale = c in STRETCHY_DELIMITERS || size <= natural ? s : s * size / max(natural, 1.0f-3)
        return glyph_box(ctx, c, glyph_scale)
    end
    a = ctx.constants.axis_height * s
    top = -(a + size / 2)
    bottom = top + size
    return stroked_delimiter(c, top, bottom, ctx)
end

"""Points along the quadratic Bézier from `p0` to `p2` with control `p1`, `p0` left out."""
function quadratic_points(p0, p1, p2, n::Int=8)
    return [((1 - t)^2 * p0[1] + 2(1 - t) * t * p1[1] + t^2 * p2[1],
        (1 - t)^2 * p0[2] + 2(1 - t) * t * p1[2] + t^2 * p2[2]) for t in (1:n) ./ n]
end

"""
The strokes of a delimiter from `top` to `bottom` (y down): a left-hand shape is drawn, and a
right-hand one is its mirror image.
"""
function stroked_delimiter(c::Char, top::Float32, bottom::Float32, ctx::MathContext)::MathBox
    s = scale(ctx)
    H = bottom - top
    line = (0.055f0 + 0.008f0 * min(H / s, 4.0f0)) * s
    side = 0.1f0 * s  # Space either side of the stroke
    middle = (top + bottom) / 2
    mirrored = c in (')', ']', '}', '⟩', '⌋', '⌉')
    shape = mirrored ? Dict(')' => '(', ']' => '[', '}' => '{', '⟩' => '⟨', '⌋' => '⌊', '⌉' => '⌈')[c] : c
    paths = Vector{NTuple{2,Float32}}[]
    width = 0.0f0
    if shape == '('
        bulge = min(0.08f0 * H + 0.1f0 * s, 0.35f0 * s)
        width = bulge + 2side + line
        right = width - side - line / 2
        exponent = H > 2s ? 0.6f0 : 0.8f0
        n = 32
        push!(paths, NTuple{2,Float32}[(right - bulge * sinpi(t)^exponent, top + H * t) for t in range(0.0f0, 1.0f0; length=n)])
    elseif shape == '['
        width = 0.3f0 * s + 2side
        left, right = side + line / 2, width - side
        push!(paths, [(right, top + line / 2), (left, top + line / 2), (left, bottom - line / 2), (right, bottom - line / 2)])
    elseif shape == '{'
        reach = min(0.12f0 * H, 0.25f0 * s)  # How far the point stands out from the stem
        width = 2reach + 2side + line
        stem = side + line / 2 + reach
        tip = side + line / 2
        right = width - side - line / 2
        r = min(reach, H / 4)
        upper = [(right, top + line / 2)]
        append!(upper, quadratic_points((right, top + line / 2), (stem, top + line / 2), (stem, top + r)))
        push!(upper, (stem, middle - r))
        append!(upper, quadratic_points((stem, middle - r), (stem, middle), (tip, middle)))
        lower = [(tip, middle)]
        append!(lower, quadratic_points((tip, middle), (stem, middle), (stem, middle + r)))
        push!(lower, (stem, bottom - r))
        append!(lower, quadratic_points((stem, bottom - r), (stem, bottom - line / 2), (right, bottom - line / 2)))
        push!(paths, upper, lower)
    elseif shape == '⟨'
        reach = min(0.12f0 * H + 0.15f0 * s, 0.45f0 * s)
        width = reach + 2side + line
        left, right = side + line / 2, width - side - line / 2
        push!(paths, [(right, top), (left, middle), (right, bottom)])
    elseif shape == '⌊'
        width = 0.3f0 * s + 2side
        left, right = side + line / 2, width - side
        push!(paths, [(left, top), (left, bottom - line / 2), (right, bottom - line / 2)])
    elseif shape == '⌈'
        width = 0.3f0 * s + 2side
        left, right = side + line / 2, width - side
        push!(paths, [(left, bottom), (left, top + line / 2), (right, top + line / 2)])
    elseif shape == '|'
        width = 2side + line
        push!(paths, [(width / 2, top), (width / 2, bottom)])
    elseif shape == '‖'
        gap = 0.15f0 * s
        width = 2side + 2line + gap
        x1, x2 = side + line / 2, side + 1.5f0 * line + gap
        push!(paths, [(x1, top), (x1, bottom)], [(x2, top), (x2, bottom)])
    elseif shape == '/' || shape == '\\'
        width = min(0.5f0 * H, 1.0f0 * s) + 2side
        left, right = side, width - side
        push!(paths, shape == '/' ? [(right, top), (left, bottom)] : [(left, top), (right, bottom)])
    end
    if mirrored
        for path in paths, k in eachindex(path)
            path[k] = (width - path[k][1], path[k][2])
        end
    end
    strokes = MathStroke[MathStroke(path, line, ctx.color) for path in paths]
    return MathBox(width, -top, bottom, MathGlyph[], MathRule[], strokes)
end

# ── Radicals ─────────────────────────────────────────────────────────────────

function layout_node(node::MathRadical, ctx::MathContext)::MathBox
    s = scale(ctx)
    k = ctx.constants
    body = layout(node.body, with_style(ctx, ctx.style, true))
    θ = k.rule_thickness * s
    gap = θ + (ctx.style === :display ? k.x_height * s : θ) / 4
    # The sign reaches a little below what it encloses, and is at least an em and a tenth tall;
    # room beyond what the body needs is split evenly above and below it.
    below = 0.12f0 * s
    total = body.height + body.depth + gap + θ + below
    extra = max(0.0f0, 1.1f0 * s - total)
    gap += extra / 2
    top = -(body.height + gap + θ)            # Top of the rule
    bottom = body.depth + below + extra / 2   # Foot of the sign
    total = bottom - top
    sign_width = s * (0.62f0 + 0.08f0 * clamp(total / s - 1.1f0, 0.0f0, 3.0f0))
    hook = min(0.5f0 * s, 0.5f0 * total)

    # The index, small and raised, pushes the sign right if it is wider than the sign's hook.
    index_box = node.index === nothing ? nothing : layout(node.index, with_style(ctx, :scriptscript))
    offset = 0.0f0
    index_piece = nothing
    if index_box !== nothing
        index_right = 0.55f0 * sign_width
        index_x = index_right - index_box.width
        offset = max(0.0f0, -index_x)
        index_bottom = bottom - 0.6f0 * total
        index_piece = (index_box, index_x + offset, index_bottom - index_box.depth)
    end

    x0 = offset
    tick_start = (x0 + 0.04f0 * s, bottom - 0.52f0 * hook)
    tick_end = (x0 + 0.17f0 * s, bottom - 0.64f0 * hook)
    foot = (x0 + 0.4f0 * sign_width, bottom)
    peak = (x0 + sign_width, top + θ / 2)
    body_x = x0 + sign_width + 0.04f0 * s
    rule_end = (body_x + body.width + 0.06f0 * s, top + θ / 2)
    strokes = [
        MathStroke([tick_start, tick_end], θ * 1.3f0, ctx.color),
        MathStroke([tick_end, foot], θ * 2.4f0, ctx.color),
        MathStroke([foot, peak, rule_end], θ, ctx.color),
    ]
    pieces = Tuple{MathBox,Float32,Float32}[(body, body_x, 0.0f0)]
    index_piece === nothing || push!(pieces, index_piece)
    height, depth = vertical_extent(pieces)
    box = combine(pieces, rule_end[1], max(height, -top), max(depth, bottom))
    append!(box.strokes, strokes)
    return box
end

# ── Accents ──────────────────────────────────────────────────────────────────

function layout_node(node::MathAccent, ctx::MathContext)::MathBox
    s = scale(ctx)
    k = ctx.constants
    base = layout(node.base, with_style(ctx, ctx.style, true))
    θ = k.rule_thickness * s
    kind = node.kind
    strokes = MathStroke[]
    rules = MathRule[]
    width = base.width
    height, depth = base.height, base.depth

    if kind === :overline
        y = -(base.height + 3θ)
        push!(rules, MathRule(0.0f0, y - θ, base.width, θ, ctx.color))
        height = -y + 2θ
    elseif kind === :underline
        y = base.depth + 3θ
        push!(rules, MathRule(0.0f0, y, base.width, θ, ctx.color))
        depth = y + 2θ
    elseif kind === :overbrace || kind === :underbrace
        brace_height = 0.28f0 * s
        if kind === :overbrace
            y_tip = -(base.height + 0.12f0 * s)
            append!(strokes, horizontal_brace(0.0f0, base.width, y_tip - brace_height, y_tip, ctx))
            height = -y_tip + brace_height
        else
            y_tip = base.depth + 0.12f0 * s
            append!(strokes, horizontal_brace(0.0f0, base.width, y_tip + brace_height, y_tip, ctx))
            depth = y_tip + brace_height
        end
    else
        wide = kind in (:widehat, :widetilde, :overrightarrow, :overleftarrow)
        skew = is_character_base(node.base) && italic_correction(node.base, ctx) > 0 ? 0.08f0 * base.height : 0.0f0
        centre = base.width / 2 + skew
        floor_y = -(max(base.height, k.x_height * s) + 0.1f0 * s)  # The accent's bottom
        line = 0.05f0 * s
        accent_width = wide ? max(base.width, 0.4f0 * s) : min(0.42f0 * s, max(0.3f0 * s, 0.9f0 * base.width))
        # A `\vec` is its own width, whatever the base's.
        left, right = kind === :vec ? (centre - 0.24f0 * s, centre + 0.24f0 * s) :
                      (centre - accent_width / 2, centre + accent_width / 2)
        accent_height = 0.0f0
        if kind === :hat || kind === :widehat || kind === :check
            accent_height = kind === :widehat ? min(0.12f0 * s + 0.04f0 * accent_width, 0.3f0 * s) : 0.14f0 * s
            apex, ends = kind === :check ? (floor_y, floor_y - accent_height) : (floor_y - accent_height, floor_y)
            push!(strokes, MathStroke([(left, ends), (centre, apex), (right, ends)], line, ctx.color))
        elseif kind === :tilde || kind === :widetilde
            accent_height = 0.12f0 * s
            amplitude = accent_height / 2
            mid_y = floor_y - amplitude
            points = NTuple{2,Float32}[(left + (right - left) * t, mid_y - amplitude * sinpi(2t)) for t in range(0.0f0, 1.0f0; length=24)]
            push!(strokes, MathStroke(points, line, ctx.color))
        elseif kind === :bar
            accent_height = line
            push!(strokes, MathStroke([(left, floor_y - line / 2), (right, floor_y - line / 2)], line, ctx.color))
        elseif kind in (:vec, :overrightarrow, :overleftarrow)
            head = 0.09f0 * s
            accent_height = 2head
            y = floor_y - head
            tip, tail = kind === :overleftarrow ? (left, right) : (right, left)
            back = kind === :overleftarrow ? head : -head
            push!(strokes, MathStroke([(tail, y), (tip, y)], line, ctx.color))
            push!(strokes, MathStroke([(tip + back, y - head), (tip, y), (tip + back, y + head)], line, ctx.color))
        elseif kind in (:dot, :ddot, :dddot)
            dot = 0.085f0 * s
            accent_height = dot
            count = kind === :dot ? 1 : kind === :ddot ? 2 : 3
            spacing = 0.2f0 * s
            for j in 1:count
                x = centre + (j - (count + 1) / 2) * spacing
                push!(strokes, MathStroke([(x - dot / 2, floor_y - dot / 2), (x + dot / 2, floor_y - dot / 2)], dot, ctx.color))
            end
        elseif kind === :acute || kind === :grave
            accent_height = 0.17f0 * s
            low_x, high_x = kind === :acute ? (centre - 0.05f0 * s, centre + 0.09f0 * s) : (centre + 0.05f0 * s, centre - 0.09f0 * s)
            push!(strokes, MathStroke([(low_x, floor_y), (high_x, floor_y - accent_height)], line * 1.3f0, ctx.color))
        elseif kind === :breve
            accent_height = 0.12f0 * s
            points = NTuple{2,Float32}[(centre + 0.14f0 * s * cospi(t), floor_y - accent_height + accent_height * sinpi(t)) for t in range(1.0f0, 0.0f0; length=16)]
            push!(strokes, MathStroke(points, line, ctx.color))
        elseif kind === :ring
            r = 0.07f0 * s
            accent_height = 2r
            points = NTuple{2,Float32}[(centre + r * cospi(t), floor_y - r + r * sinpi(t)) for t in range(0.0f0, 2.0f0; length=20)]
            push!(strokes, MathStroke(points, line, ctx.color))
        end
        height = max(base.height, -floor_y + accent_height + line)
        width = max(base.width, right)
    end
    box = combine([(base, 0.0f0, 0.0f0)], width, height, depth)
    append!(box.strokes, strokes)
    append!(box.rules, rules)
    return box
end

"""
A horizontal brace from `left` to `right`: its ends at `y_ends`, its point (in the middle) at
`y_tip` (above the ends for an over-brace, below them for an under-brace).
"""
function horizontal_brace(left::Float32, right::Float32, y_ends::Float32, y_tip::Float32, ctx::MathContext)::Vector{MathStroke}
    s = scale(ctx)
    line = 0.05f0 * s
    centre = (left + right) / 2
    y_stem = (y_ends + y_tip) / 2
    r = min(0.12f0 * s, (right - left) / 4)
    half(start_x, direction) = begin
        points = NTuple{2,Float32}[(start_x, y_ends)]
        append!(points, quadratic_points((start_x, y_ends), (start_x, y_stem), (start_x + direction * r, y_stem)))
        push!(points, (centre - direction * r, y_stem))
        append!(points, quadratic_points((centre - direction * r, y_stem), (centre, y_stem), (centre, y_tip)))
        points
    end
    return MathStroke[MathStroke(half(left, 1.0f0), line, ctx.color), MathStroke(half(right, -1.0f0), line, ctx.color)]
end

# ── Arrays ───────────────────────────────────────────────────────────────────

"""
TeX's `\\lineskip`, 1 pt: the least space between a row taller than its strut and the next.
"""
const ARRAY_LINESKIP = 0.1f0

function layout_node(node::MathArray, ctx::MathContext)::MathBox
    style = smaller_style(node.style, ctx.style)
    cell_ctx = with_style(ctx, style, false)
    s = scale(cell_ctx)
    outer_s = scale(ctx)
    ncols = maximum(length, node.rows; init=0)
    ncols == 0 && return empty_box()
    cells = Matrix{MathBox}(undef, length(node.rows), ncols)
    for (i, row) in enumerate(node.rows), j in 1:ncols
        cell = j <= length(row) ? row[j] : MathRow()
        # In `aligned` a right-hand cell starts as if after something, so `&= b` spaces its `=`.
        cells[i, j] = node.pairs && iseven(j) ? layout_row(MathNode[MathRow(), cell], cell_ctx) : layout(cell, cell_ctx)
    end
    strut_height, strut_depth = 0.84f0 * s, 0.36f0 * s
    content_heights = Float32[maximum(j -> cells[i, j].height, 1:ncols) for i in axes(cells, 1)]
    content_depths = Float32[maximum(j -> cells[i, j].depth, 1:ncols) for i in axes(cells, 1)]
    heights = max.(strut_height, content_heights)
    depths = max.(strut_depth, content_depths)
    widths = Float32[maximum(i -> cells[i, j].width, axes(cells, 1)) for j in 1:ncols]
    gap = node.column_gap * outer_s

    xs = zeros(Float32, ncols)
    x = 0.0f0
    for j in 1:ncols
        xs[j] = x
        x += widths[j]
        j < ncols && (x += node.pairs ? (isodd(j) ? 0.0f0 : gap) : gap)
    end
    total_width = x

    baselines = zeros(Float32, length(heights))
    y = 0.0f0
    for i in eachindex(heights)
        if i > 1
            # Baselines a strut apart (TeX's \baselineskip), unless the rows are taller than
            # their struts and would touch: then \lineskip between them.
            tall = content_depths[i-1] > strut_depth || content_heights[i] > strut_height
            extra = i - 1 <= length(node.row_extra) ? node.row_extra[i-1] : 0.0f0
            y += depths[i-1] + (node.row_gap + (tall ? ARRAY_LINESKIP : 0.0f0) + extra) * outer_s
        end
        y += heights[i]
        baselines[i] = y
    end
    total = y + depths[end]
    # The whole grid centred on the axis.
    shift = -(ctx.constants.axis_height * outer_s + total / 2)

    pieces = Tuple{MathBox,Float32,Float32}[]
    for i in axes(cells, 1), j in 1:ncols
        cell = cells[i, j]
        align = node.align[mod1(j, length(node.align))]
        dx = align === :l ? 0.0f0 : align === :r ? widths[j] - cell.width : (widths[j] - cell.width) / 2
        push!(pieces, (cell, xs[j] + dx, baselines[i] + shift))
    end
    return combine(pieces, total_width, -shift, total + shift)
end
