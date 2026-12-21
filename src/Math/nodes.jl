"""
The class of an atom, which decides the space TeX puts between two neighbours (`MATH_SPACING`): an
ordinary symbol, a large operator, a binary operator, a relation, an opening or closing delimiter,
punctuation, or an inner list (a fraction, a `\\left … \\right` group).
"""
@enum AtomClass::UInt8 ORD OP BIN REL OPEN CLOSE PUNCT INNER

"""
What a formula is parsed into: a tree of these.
"""
abstract type MathNode end

"""
A list of nodes set side by side — a formula, a `{group}`, a cell.
"""
struct MathRow <: MathNode
    items::Vector{MathNode}
end

MathRow() = MathRow(MathNode[])

"""
One character with its class and alphabet. `variant` is applied when the formula is laid out
(`styled_char`), so a font without the mathematical alphabets still draws the plain letter:
`:normal` (letters italic, the rest upright), `:rm`, `:it`, `:bf`, `:bfit`, `:bb`, `:cal`,
`:frak`, `:sf`, `:tt`.
"""
struct MathSymbol <: MathNode
    char::Char
    class::AtomClass
    variant::Symbol
end

"""
Upright text — `\\text{…}`, an operator's name — drawn as written, spaces kept.
"""
struct MathText <: MathNode
    text::String
    variant::Symbol
end

"""
A large operator: `∑`, `∫`, or a named one (`lim`, `max`) whose body is text. `limits` is
`:auto` (above and below in display style, beside otherwise), `:limits` or `:nolimits`.
"""
struct MathOperator <: MathNode
    body::Union{MathSymbol,MathText}
    large::Bool   # A symbol drawn larger in display style; a named operator is not
    limits::Symbol
end

"""
A base with a superscript, a subscript, or both.
"""
struct MathScripts <: MathNode
    base::MathNode
    sup::Union{Nothing,MathNode}
    sub::Union{Nothing,MathNode}
end

"""
A fraction, or a binomial (`rule=false`, between parentheses). `style` is `:auto`, or `:display`
and `:text` for `\\dfrac` and `\\tfrac`.
"""
struct MathFraction <: MathNode
    numerator::MathNode
    denominator::MathNode
    rule::Bool
    left::Char    # '\0' for none
    right::Char
    style::Symbol
end

"""
A square root, or an `index`th root.
"""
struct MathRadical <: MathNode
    body::MathNode
    index::Union{Nothing,MathNode}
end

"""
`\\left … \\right`: delimiters that grow to the height of what is between them. `'\\0'` is the
invisible delimiter `.`. A `\\middle` is a `MathMiddle` in `body`.
"""
struct MathDelimited <: MathNode
    left::Char
    body::MathRow
    right::Char
end

"""
`\\middle|` inside a `\\left … \\right` group: as tall as the group.
"""
struct MathMiddle <: MathNode
    char::Char
end

"""
A delimiter of a fixed size — `\\big(` is 1, `\\Bigg)` is 4.
"""
struct MathBigDelimiter <: MathNode
    char::Char
    size::Int
    class::AtomClass
end

"""
An accent over (or a line under) a base. `kind` names it — `:hat`, `:widehat`, `:tilde`, `:bar`,
`:vec`, `:dot`, `:ddot`, `:dddot`, `:acute`, `:grave`, `:check`, `:breve`, `:overline`,
`:underline`, `:overbrace`, `:underbrace`, `:overrightarrow`, `:overleftarrow`.
"""
struct MathAccent <: MathNode
    base::MathNode
    kind::Symbol
end

"""
Horizontal space, in em (a negative one, `\\!`, pulls its neighbours together).
"""
struct MathSpace <: MathNode
    width::Float32
end

"""
A grid: a matrix, `cases`, `aligned`, `array`. `align` holds one of `:l`, `:c`, `:r` per column
(repeated if there are more columns); `column_gap` the space between columns in em, and for
`aligned` `pairs=true` puts no gap inside a right-left pair and `column_gap` between pairs.
`style` is the style the cells are set in: `:display` or `:text`, or `:script` for `smallmatrix`.

Rows are spaced as TeX spaces lines: baselines a strut apart, or, where a row is taller than its
strut, its bottom and the next top `ARRAY_LINESKIP` apart; `row_gap` (em) is added to both — amsmath's
`\\jot` for `aligned`. `row_extra[i]` is the space a `\\\\[len]` asks for under row `i`, in em (empty:
none).
"""
struct MathArray <: MathNode
    rows::Vector{Vector{MathNode}}
    align::Vector{Symbol}
    column_gap::Float32
    pairs::Bool
    style::Symbol
    row_gap::Float32
    row_extra::Vector{Float32}
end

MathArray(rows, align, column_gap, pairs, style, row_gap) =
    MathArray(rows, align, column_gap, pairs, style, row_gap, Float32[])

"""
The rest of a group set in another style: `\\displaystyle`, `\\textstyle`, `\\scriptstyle`,
`\\scriptscriptstyle`.
"""
struct MathStyleChange <: MathNode
    style::Symbol
    body::MathRow
end

"""
Content drawn in a colour of its own: `\\color{red}{x}`, `\\textcolor{red}{x}`.
"""
struct MathColored <: MathNode
    color::NTuple{4,Float32}
    body::MathNode
end

"""
Source the parser could not read — an unknown command — drawn as written, in the error colour.
"""
struct MathError <: MathNode
    text::String
end

"""Every type of node, for `as_node_type`. A new node type goes here."""
const MATH_NODE_TYPES = (MathRow, MathSymbol, MathText, MathOperator, MathScripts, MathFraction, MathRadical,
    MathDelimited, MathMiddle, MathBigDelimiter, MathAccent, MathSpace, MathArray, MathStyleChange,
    MathColored, MathError)

"""
    as_node_type(f, node)

`f(node)`, called with `node` as its own type. The tree holds its children as `MathNode`, and a call
on one would be a dispatch at run time, which `juliac --trim` cannot compile. The node types are
Fugl's own, so this asks which one `node` is, one after another, and each call is static. A
function with a method per node type is reached through it (`layout`, `atom_class`).
"""
function as_node_type end

@eval function as_node_type(f::F, @nospecialize(node::MathNode)) where {F}
    $([:(node isa $T && return f(node)) for T in MATH_NODE_TYPES]...)
    throw(ArgumentError("a MathNode type missing from MATH_NODE_TYPES"))
end

# ── Equality, for tests ──────────────────────────────────────────────────────

for T in (:MathRow, :MathSymbol, :MathText, :MathOperator, :MathScripts, :MathFraction, :MathRadical,
    :MathDelimited, :MathMiddle, :MathBigDelimiter, :MathAccent, :MathSpace, :MathArray, :MathStyleChange,
    :MathColored, :MathError)
    @eval Base.:(==)(a::$T, b::$T) = all(getfield(a, f) == getfield(b, f) for f in fieldnames($T))
end
