"""
Reads LaTeX math one character at a time. `variant` is the alphabet letters are set in, changed
inside `\\mathbf{…}` and its kin.
"""
mutable struct LatexParser
    chars::Vector{Char}
    pos::Int
    variant::Symbol
end

at_end(p::LatexParser)::Bool = p.pos > length(p.chars)
peek_char(p::LatexParser, offset::Int=0)::Char = p.pos + offset <= length(p.chars) ? p.chars[p.pos+offset] : '\0'
advance!(p::LatexParser, n::Int=1) = (p.pos += n; nothing)

function skip_spaces!(p::LatexParser)
    while !at_end(p) && isspace(peek_char(p))
        advance!(p)
    end
end

"""
    parse_latex(source::AbstractString)::MathRow

The formula `source` (LaTeX math, without the `\$` around it) as a tree.

Nothing is refused: a command the parser does not know becomes a `MathError` that is drawn as
written, a missing `}` closes at the end, a stray `}` is dropped. A formula being typed is drawn at
every keystroke. A formula with rows (`\\\\`) or alignment points (`&`) at its top level is set as
`aligned` — the lines of a display block.
"""
function parse_latex(source::AbstractString)::MathRow
    p = LatexParser(collect(source), 1, :normal)
    rows, extra = parse_cells!(p, :top)
    return length(rows) == 1 && length(rows[1]) == 1 ? as_row(rows[1][1]) :
           MathRow(MathNode[aligned_array(rows, extra)])
end

as_row(node::MathNode)::MathRow = node isa MathRow ? node : MathRow(MathNode[node])

"""
Items up to the end of the group `context` names, without consuming what ends it:
`:top` (the end), `:group` (`}`), `:cell` (`&`, `\\\\`, `\\end`), `:delimited` (`\\right`).
"""
function parse_items!(p::LatexParser, context::Symbol)::Vector{MathNode}
    items = MathNode[]
    while true
        skip_spaces!(p)
        at_end(p) && break
        c = peek_char(p)
        if c == '}'
            context === :group && break
            advance!(p)  # A stray `}`: dropped
            continue
        end
        if context === :cell || context === :top
            (c == '&' || (c == '\\' && peek_char(p, 1) == '\\')) && break
        end
        if c == '\\'
            name = peek_command(p)
            name == "end" && context !== :top && break
            name == "right" && context === :delimited && break
            if haskey(MATH_STYLE_COMMANDS, name)
                advance!(p, 1 + length(name))
                rest = parse_items!(p, context)
                push!(items, MathStyleChange(MATH_STYLE_COMMANDS[name], MathRow(rest)))
                break
            end
            if name in ("limits", "nolimits")
                advance!(p, 1 + length(name))
                set_limits!(items, Symbol(name))
                continue
            end
        end
        item = parse_item!(p)
        item === nothing || push!(items, item)
    end
    return items
end

const MATH_STYLE_COMMANDS = Dict{String,Symbol}(
    "displaystyle" => :display, "textstyle" => :text, "scriptstyle" => :script,
    "scriptscriptstyle" => :scriptscript,
)

"""Whether `node` is a row with nothing in it."""
is_empty_row(node::MathNode)::Bool = node isa MathRow && isempty(node.items)

"""`\\limits` / `\\nolimits` after an operator: set where its scripts go."""
function set_limits!(items::Vector{MathNode}, limits::Symbol)
    isempty(items) && return
    last_item = items[end]
    if last_item isa MathOperator
        items[end] = MathOperator(last_item.body, last_item.large, limits)
    elseif last_item isa MathScripts
        op = last_item.base
        op isa MathOperator || return
        items[end] = MathScripts(MathOperator(op.body, op.large, limits), last_item.sup, last_item.sub)
    end
end

"""The command name at the parser's position (just after the `\\`), without consuming it."""
function peek_command(p::LatexParser)::String
    peek_char(p) == '\\' || return ""
    first = peek_char(p, 1)
    first == '\0' && return ""
    isletter(first) || return string(first)
    k = 1
    while isletter(peek_char(p, k))
        k += 1
    end
    return String(p.chars[p.pos+1:p.pos+k-1])
end

"""Consume `\\name` and return `name`; a starred form (`\\operatorname*`) keeps its `*`."""
function read_command!(p::LatexParser)::String
    name = peek_command(p)
    advance!(p, 1 + length(name))
    if peek_char(p) == '*' && name in ("operatorname",)
        advance!(p)
        name *= "*"
    end
    return name
end

"""An atom with whatever scripts follow it (`x^2`, `a_i^j`, `f'`)."""
function parse_item!(p::LatexParser)::Union{Nothing,MathNode}
    c = peek_char(p)
    base = if c == '^' || c == '_'
        MathRow()  # A script with nothing before it hangs off an empty base
    else
        parse_atom!(p)
    end
    base === nothing && return nothing
    base isa MathSpace && return base
    sup = nothing
    sub = nothing
    while true
        skip_spaces!(p)
        c = peek_char(p)
        if c == '\'' && sup === nothing && sub === nothing
            # A prime is the font's own raised glyph, set after its base at full size, not a
            # superscript of one: `f'^2` is `f′` with the 2 above.
            primes = 0
            while peek_char(p) == '\''
                primes += 1
                advance!(p)
            end
            prime = MathSymbol(primes == 1 ? '′' : primes == 2 ? '″' : '‴', ORD, :rm)
            base = MathRow(MathNode[base, prime])
        elseif c == '^' && sup === nothing
            advance!(p)
            sup = parse_argument!(p)
        elseif c == '\\' && peek_command(p) in ("limits", "nolimits") && sup === nothing && sub === nothing &&
               base isa MathOperator
            # `\sum\limits_0^1`: the switch sits between the operator and its scripts.
            limits = Symbol(read_command!(p))
            base = MathOperator(base.body, base.large, limits)
        elseif c == '_' && sub === nothing
            advance!(p)
            sub = parse_argument!(p)
        else
            break
        end
    end
    sup === nothing && sub === nothing && return base
    return MathScripts(base, sup, sub)
end

"""
A script's or a command's argument: a `{group}`, one command, or one character. A missing
argument is an empty group.
"""
function parse_argument!(p::LatexParser)::MathNode
    skip_spaces!(p)
    at_end(p) && return MathRow()
    c = peek_char(p)
    if c == '{'
        advance!(p)
        items = parse_items!(p, :group)
        peek_char(p) == '}' && advance!(p)
        return length(items) == 1 ? items[1] : MathRow(items)
    end
    c == '}' && return MathRow()
    atom = parse_atom!(p)
    return atom === nothing ? MathRow() : atom
end

"""The raw text of a `{…}` argument, braces balanced, for `\\text` and `\\begin`."""
function read_braced_text!(p::LatexParser)::String
    skip_spaces!(p)
    peek_char(p) == '{' || return at_end(p) ? "" : (c = peek_char(p); advance!(p); string(c))
    advance!(p)
    depth = 1
    io = IOBuffer()
    while !at_end(p)
        c = peek_char(p)
        if c == '\\' && peek_char(p, 1) in ('{', '}', '\\', '$', '%', '&', '#', '_')
            print(io, peek_char(p, 1) == '\\' ? ' ' : peek_char(p, 1))
            advance!(p, 2)
            continue
        end
        c == '{' && (depth += 1)
        if c == '}'
            depth -= 1
            if depth == 0
                advance!(p)
                break
            end
        end
        print(io, c)
        advance!(p)
    end
    return String(take!(io))
end

"""An optional `[…]` argument, as a row, or `nothing`."""
function parse_optional!(p::LatexParser)::Union{Nothing,MathNode}
    skip_spaces!(p)
    peek_char(p) == '[' || return nothing
    advance!(p)
    items = MathNode[]
    while !at_end(p) && peek_char(p) != ']'
        skip_spaces!(p)
        peek_char(p) == ']' && break
        item = parse_item!(p)
        item === nothing || push!(items, item)
    end
    peek_char(p) == ']' && advance!(p)
    return MathRow(items)
end

"""One atom: a group, a character, or a command and its arguments."""
function parse_atom!(p::LatexParser)::Union{Nothing,MathNode}
    skip_spaces!(p)
    at_end(p) && return nothing
    c = peek_char(p)
    if c == '{'
        advance!(p)
        items = parse_items!(p, :group)
        peek_char(p) == '}' && advance!(p)
        return MathRow(items)
    end
    c == '\\' && return parse_command!(p)
    advance!(p)
    c == '~' && return MathSpace(1 / 3)
    if c == '&' || c == '}'
        return nothing
    end
    char, class = math_char_class(c)
    return MathSymbol(char, class, p.variant)
end

function parse_command!(p::LatexParser)::Union{Nothing,MathNode}
    name = read_command!(p)
    isempty(name) && return MathError("\\")

    space = get(MATH_SPACES, name, nothing)
    space === nothing || return MathSpace(space)

    symbol = get(MATH_SYMBOLS, name, nothing)
    symbol === nothing || return MathSymbol(symbol[1], symbol[2], is_greek_letter_command(name) ? p.variant : :rm)

    operator = get(MATH_LARGE_OPERATORS, name, nothing)
    operator === nothing || return MathOperator(MathSymbol(operator, OP, :rm), true, :auto)

    if name in MATH_NAMED_OPERATORS
        text = get(MATH_OPERATOR_SPELLING, name, name)
        return MathOperator(MathText(text, :rm), false, name in MATH_LIMIT_OPERATORS ? :auto : :nolimits)
    end
    if name == "operatorname" || name == "operatorname*"
        text = read_braced_text!(p)
        return MathOperator(MathText(text, :rm), false, endswith(name, "*") ? :auto : :nolimits)
    end

    if name in ("frac", "dfrac", "tfrac", "cfrac")
        numerator = parse_argument!(p)
        denominator = parse_argument!(p)
        style = name == "dfrac" || name == "cfrac" ? :display : name == "tfrac" ? :text : :auto
        return MathFraction(numerator, denominator, true, '\0', '\0', style)
    end
    if name in ("binom", "dbinom", "tbinom")
        top = parse_argument!(p)
        bottom = parse_argument!(p)
        style = name == "dbinom" ? :display : name == "tbinom" ? :text : :auto
        return MathFraction(top, bottom, false, '(', ')', style)
    end
    if name == "sqrt"
        index = parse_optional!(p)
        return MathRadical(parse_argument!(p), index)
    end
    if name == "left"
        left = parse_delimiter!(p)
        body = parse_items!(p, :delimited)
        right = '\0'
        if peek_command(p) == "right"
            read_command!(p)
            right = parse_delimiter!(p)
        end
        return MathDelimited(left, MathRow(body), right)
    end
    name == "middle" && return MathMiddle(parse_delimiter!(p))
    name == "right" && (parse_delimiter!(p); return nothing)  # A `\right` with no `\left`
    big = get(MATH_BIG_COMMANDS, name, nothing)
    if big !== nothing
        char = parse_delimiter!(p)
        class = big[2] === ORD ? delimiter_class(char) : big[2]
        return MathBigDelimiter(char, big[1], class)
    end

    accent = get(MATH_ACCENTS, name, nothing)
    accent === nothing || return MathAccent(parse_argument!(p), accent)

    variant = get(MATH_FONT_COMMANDS, name, nothing)
    if variant !== nothing
        previous = p.variant
        p.variant = variant
        argument = parse_argument!(p)
        p.variant = previous
        return argument isa MathRow ? argument : MathRow(MathNode[argument])
    end
    text_variant = get(MATH_TEXT_COMMANDS, name, nothing)
    text_variant === nothing || return MathText(read_braced_text!(p), text_variant)

    if name == "color" || name == "textcolor"
        color = parse_color(read_braced_text!(p))
        body = if name == "color" && peek_char(p) != '{'
            # `\color{red} x y`: the rest of the group
            MathRow(parse_items!(p, :group))
        else
            parse_argument!(p)
        end
        return color === nothing ? body : MathColored(color, body)
    end

    if name == "not"
        atom = parse_atom!(p)
        # Only a symbol has a negated form; asking that first keeps the call on a concrete type.
        return atom === nothing ? MathRow() : atom isa MathSymbol ? negate(atom) : atom
    end
    name == "begin" && return parse_environment!(p, read_braced_text!(p))
    name in ("mathop",) && return MathOperator(MathText(read_braced_text!(p), :rm), false, :auto)
    name in ("mathbin", "mathrel", "mathord", "mathopen", "mathclose", "mathpunct") &&
        return class_override(parse_argument!(p), name)
    name in ("overset", "stackrel") && return stacked(parse_argument!(p), parse_argument!(p), :over)
    name == "underset" && return stacked(parse_argument!(p), parse_argument!(p), :under)
    name in ("phantom", "hphantom", "vphantom") && (parse_argument!(p); return MathSpace(0.0f0))
    name in ("displaylimits",) && return nothing
    name in ("nonumber", "notag", "label") && (name == "label" && read_braced_text!(p); return nothing)

    return MathError("\\" * name)
end

is_greek_letter_command(name::String)::Bool =
    haskey(MATH_SYMBOLS, name) && is_small_greek(MATH_SYMBOLS[name][1]) ||
    name in ("epsilon", "vartheta", "varphi", "phi", "varrho", "varpi", "varkappa", "partial")

"""The delimiter after `\\left`, `\\right`, `\\middle` or `\\big`: `'\\0'` for `.`."""
function parse_delimiter!(p::LatexParser)::Char
    skip_spaces!(p)
    at_end(p) && return '\0'
    c = peek_char(p)
    if c == '\\'
        name = read_command!(p)
        name in ("{", "lbrace") && return '{'
        name in ("}", "rbrace") && return '}'
        name in ("|", "Vert", "lVert", "rVert") && return '‖'
        name in ("vert", "lvert", "rvert", "mid") && return '|'
        name == "backslash" && return '\\'
        symbol = get(MATH_SYMBOLS, name, nothing)
        return symbol === nothing ? '\0' : symbol[1]
    end
    advance!(p)
    c == '.' && return '\0'
    c == '<' && return '⟨'
    c == '>' && return '⟩'
    return c
end

delimiter_class(c::Char)::AtomClass = c in ('(', '[', '{', '⟨', '⌊', '⌈') ? OPEN :
                                      c in (')', ']', '}', '⟩', '⌋', '⌉') ? CLOSE : ORD

"""`\\not=` and its kin: the negated relation where Unicode has one."""
function negate(node::MathSymbol)::MathSymbol
    negated = get(Dict('=' => '≠', '<' => '≮', '>' => '≯', '≤' => '≰', '≥' => '≱', '∈' => '∉', '≡' => '≢',
            '∼' => '≁', '≅' => '≇', '⊂' => '⊄', '⊃' => '⊅', '⊆' => '⊈', '⊇' => '⊉', '∣' => '∤', '∥' => '∦'),
        node.char, nothing)
    return negated === nothing ? node : MathSymbol(negated, node.class, node.variant)
end

function class_override(@nospecialize(node::MathNode), name::String)::MathNode
    class = Dict("mathbin" => BIN, "mathrel" => REL, "mathord" => ORD, "mathopen" => OPEN,
        "mathclose" => CLOSE, "mathpunct" => PUNCT)[name]
    node isa MathSymbol && return MathSymbol(node.char, class, node.variant)
    return node
end

"""`\\overset{a}{=}`: `a` set small above (or below) the base, which keeps the base's class."""
function stacked(@nospecialize(script::MathNode), @nospecialize(base::MathNode), where::Symbol)::MathNode
    op_body = base isa MathSymbol ? base : nothing
    if op_body !== nothing
        sup, sub = where === :over ? (script, nothing) : (nothing, script)
        return MathScripts(MathOperator(MathSymbol(op_body.char, op_body.class, op_body.variant), false, :limits), sup, sub)
    end
    return where === :over ? MathScripts(MathOperator(MathText("", :rm), false, :limits), script, nothing) :
           MathScripts(MathOperator(MathText("", :rm), false, :limits), nothing, script)
end

"""`red`, `#c03030` or `#c33` as RGBA, or `nothing`."""
function parse_color(name::AbstractString)::Union{Nothing,NTuple{4,Float32}}
    name = strip(name)
    named = get(MATH_COLORS, lowercase(name), nothing)
    named === nothing || return named
    hex = startswith(name, '#') ? name[2:end] : name
    all(c -> isxdigit(c), hex) || return nothing
    digits = length(hex) == 3 ? join(string(c, c) for c in hex) : hex
    length(digits) == 6 || return nothing
    channel(i) = Float32(parse(Int, digits[i:i+1]; base=16) / 255)
    return (channel(1), channel(3), channel(5), 1.0f0)
end

# ── Environments ─────────────────────────────────────────────────────────────

"""
Rows of cells up to `\\end` (or the end of the formula): `&` between cells, `\\\\` between rows,
and the space each row's `\\\\[len]` asks for under it, in em. An empty last row — a trailing
`\\\\` — is dropped.
"""
function parse_cells!(p::LatexParser, context::Symbol)::Tuple{Vector{Vector{MathNode}},Vector{Float32}}
    rows = Vector{MathNode}[]
    extra = Float32[]
    row = MathNode[]
    while true
        items = parse_items!(p, context === :top ? :top : :cell)
        push!(row, length(items) == 1 ? items[1] : MathRow(items))
        skip_spaces!(p)
        if peek_char(p) == '&'
            advance!(p)
            continue
        end
        if peek_char(p) == '\\' && peek_char(p, 1) == '\\'
            advance!(p, 2)
            push!(extra, parse_optional_length!(p))
            push!(rows, row)
            row = MathNode[]
            continue
        end
        push!(rows, row)
        push!(extra, 0.0f0)
        break
    end
    if length(rows) > 1 && length(rows[end]) == 1 && is_empty_row(rows[end][1])
        pop!(rows)
        pop!(extra)
    end
    return rows, extra
end

"""
Lengths in em, for a 10 pt font (TeX's units; `mu` is a math unit, 1/18 em; `ex` is taken as
0.43 em).
"""
const LATEX_LENGTH_UNITS = Dict{String,Float32}(
    "pt" => 0.1f0, "em" => 1.0f0, "ex" => 0.43f0, "mu" => 1.0f0 / 18, "pc" => 1.2f0,
    "in" => 7.227f0, "cm" => 2.8453f0, "mm" => 0.28453f0, "bp" => 0.100375f0,
    "dd" => 0.107f0, "cc" => 1.284f0, "sp" => 0.1f0 / 65536)

"""
`\\\\[4pt]`: the space in em (`0` if there is none, or it is not a length). Read up to the `]`.
"""
function parse_optional_length!(p::LatexParser)::Float32
    skip_spaces!(p)
    peek_char(p) == '[' || return 0.0f0
    advance!(p)
    text = Char[]
    while !at_end(p) && peek_char(p) != ']'
        push!(text, peek_char(p))
        advance!(p)
    end
    advance!(p)
    return latex_length_em(String(text))
end

"""`"6pt"`, `"-0.5em"`, `".2 ex"` in em; `0` for anything else."""
function latex_length_em(text::AbstractString)::Float32
    m = match(r"^\s*([+-]?(?:\d+\.?\d*|\.\d+))\s*([a-z]{2})\s*$", text)
    m === nothing && return 0.0f0
    unit = get(LATEX_LENGTH_UNITS, m.captures[2], nothing)
    unit === nothing && return 0.0f0
    return parse(Float32, m.captures[1]) * unit
end

"""amsmath's `\\jot`, the space `aligned` and `gathered` add between rows: 3 pt."""
const MATH_JOT = 0.3f0

aligned_array(rows::Vector{Vector{MathNode}}, extra::Vector{Float32}=Float32[])::MathArray =
    MathArray(rows, [:r, :l], 2.0f0, true, :display, MATH_JOT, extra)

"""What `\\begin{name}` opens, up to its `\\end{name}`."""
function parse_environment!(p::LatexParser, name::String)::MathNode
    spec = name == "array" ? read_braced_text!(p) : ""
    rows, extra = parse_cells!(p, :cell)
    if peek_command(p) == "end"
        read_command!(p)
        read_braced_text!(p)
    end
    base = replace(name, "*" => "")
    matrix(left, right) = begin
        grid = MathArray(rows, [:c], 1.0f0, false, :text, 0.0f0, extra)
        left == '\0' && right == '\0' ? grid : MathDelimited(left, MathRow(MathNode[grid]), right)
    end
    base == "matrix" && return matrix('\0', '\0')
    base == "pmatrix" && return matrix('(', ')')
    base == "bmatrix" && return matrix('[', ']')
    base == "Bmatrix" && return matrix('{', '}')
    base == "vmatrix" && return matrix('|', '|')
    base == "Vmatrix" && return matrix('‖', '‖')
    base == "smallmatrix" && return MathArray(rows, [:c], 0.4f0, false, :script, 0.0f0, extra)
    if base in ("cases", "dcases", "rcases")
        grid = MathArray(rows, [:l, :l], 1.0f0, false, base == "dcases" ? :display : :text, 0.0f0, extra)
        return base == "rcases" ? MathDelimited('\0', MathRow(MathNode[grid]), '}') :
               MathDelimited('{', MathRow(MathNode[grid]), '\0')
    end
    base in ("aligned", "align", "alignat", "split", "eqnarray", "flalign") && return aligned_array(rows, extra)
    base in ("gathered", "gather", "multline", "equation") &&
        return length(rows) == 1 && length(rows[1]) == 1 ? rows[1][1] :
               MathArray(rows, [:c], 1.0f0, false, :display, MATH_JOT, extra)
    if base == "array"
        align = Symbol[Symbol(c) for c in spec if c in ('l', 'c', 'r')]
        isempty(align) && push!(align, :c)
        return MathArray(rows, align, 1.0f0, false, :text, 0.0f0, extra)
    end
    return MathError("\\begin{$name}")
end
