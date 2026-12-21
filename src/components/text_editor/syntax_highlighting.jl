"""
The colours code is drawn in, by what a run of it is. Chosen for a dark background: a code block
draws its own (`CodeEditorStyle`), so they hold whatever is behind the block.
"""
const SYNTAX_COLORS = (
    text=Vec4{Float32}(0.9f0, 0.9f0, 0.9f0, 1.0f0),
    keyword=Vec4{Float32}(0.8f0, 0.4f0, 0.8f0, 1.0f0),
    string=Vec4{Float32}(0.4f0, 0.8f0, 0.4f0, 1.0f0),
    comment=Vec4{Float32}(0.6f0, 0.6f0, 0.6f0, 1.0f0),
    number=Vec4{Float32}(0.4f0, 0.6f0, 1.0f0, 1.0f0),
    operator=Vec4{Float32}(1.0f0, 0.8f0, 0.4f0, 1.0f0),
    function_call=Vec4{Float32}(0.86f0, 0.86f0, 0.43f0, 1.0f0),
    type_name=Vec4{Float32}(0.3f0, 0.8f0, 0.8f0, 1.0f0),
)

"""Names a language goes by, as a Markdown fence or a file extension writes it."""
const CODE_LANGUAGE_ALIASES = Dict{String,Symbol}(
    "julia" => :julia, "jl" => :julia,
    "c" => :c, "h" => :c,
    "cpp" => :cpp, "c++" => :cpp, "cc" => :cpp, "cxx" => :cpp, "hpp" => :cpp, "hh" => :cpp, "hxx" => :cpp,
    "markdown" => :markdown, "md" => :markdown,
    "" => :plain, "text" => :plain, "plain" => :plain, "txt" => :plain,
)

"""
    code_language(name) -> Symbol

The language a fence's info string (` ```julia `, ` ```c++ {.numberLines} `) or an extension names.
Only the first word counts. A name with no alias is kept as its own symbol, so it is drawn plain
unless an application registers it (`register_code_language!`).
"""
function code_language(name::AbstractString)::Symbol
    words = split(name)
    word = isempty(words) ? "" : lowercase(first(words))
    return get(CODE_LANGUAGE_ALIASES, word, Symbol(word))
end

"""
    tokenize_line(line, language, entry_state) -> LineTokenData

One line coloured as `language`, starting in `entry_state`.
"""
function tokenize_line(line::String, language::Symbol, entry_state::Symbol)::LineTokenData
    runs, exit_state = tokenize_language_line(language, line, entry_state)
    return LineTokenData(line, language, entry_state, exit_state, runs)
end

"""
    tokenize_language_line(language, line, entry_state) -> (runs, exit_state)

`tokenize_code_line` for `language`, or a registered language's tokenizer. Each built-in language is
named rather than reached through `Val(language)`: a type made from a value at run time is a dynamic
dispatch, which `juliac --trim` cannot compile.
"""
function tokenize_language_line(language::Symbol, line::String, entry_state::Symbol)::Tuple{Vector{SyntaxRun},Symbol}
    language === :julia && return tokenize_code_line(Val(:julia), line, entry_state)
    language === :c && return tokenize_code_line(Val(:c), line, entry_state)
    language === :cpp && return tokenize_code_line(Val(:cpp), line, entry_state)
    language === :markdown && return tokenize_code_line(Val(:markdown), line, entry_state)
    return tokenize_registered_line(language, line, entry_state)
end

"""What colours a line: its runs and the state it leaves."""
const LineTokenizer = Callback{Tuple{Vector{SyntaxRun},Symbol},Tuple{String,Symbol}}

"""The languages an application added, by name (`register_code_language!`)."""
const REGISTERED_CODE_LANGUAGES = Dict{Symbol,LineTokenizer}()

"""
    register_code_language!(language::Symbol, tokenize)

Colour code in `language` with `tokenize(line::String, entry_state::Symbol) -> (runs, exit_state)`,
as the built-in `tokenize_code_line` methods do (`runs` a `Vector{SyntaxRun}`; `entry_state` is
`:code` at the first line and whatever the line before left after it). Register when the program
runs — in `__init__` or before `run` — not at load time: a callback kept from a precompiled or
JuliaC image has lost its pointer.
"""
register_code_language!(language::Symbol, tokenize::F) where {F} =
    (REGISTERED_CODE_LANGUAGES[language] = LineTokenizer(tokenize); nothing)

function tokenize_registered_line(language::Symbol, line::String, entry_state::Symbol)::Tuple{Vector{SyntaxRun},Symbol}
    tokenize = get(REGISTERED_CODE_LANGUAGES, language, nothing)
    return tokenize === nothing ? (SyntaxRun[], :code) : tokenize(line, entry_state)
end

"""
    highlight_code(text, language) -> Vector{LineTokenData}

Every line of `text`, each read from the state the one before it left.
"""
function highlight_code(text::AbstractString, language::Symbol)::Vector{LineTokenData}
    result = LineTokenData[]
    entry_state = :code
    for line in split(text, '\n')
        data = tokenize_line(String(line), language, entry_state)
        push!(result, data)
        entry_state = data.exit_state
    end
    return result
end

"""
    tokenize_code_line(::Val{language}, line, entry_state) -> (runs, exit_state)

`runs` are `(byte position, text, colour)`, in order; the gaps between them are drawn in
`SYNTAX_COLORS.text`. The built-in languages; `tokenize_line` names each, and an application adds
one with `register_code_language!` rather than a method here.
"""
tokenize_code_line(::Val, ::String, ::Symbol) = (SyntaxRun[], :code)

# ---------------------------------------------------------------------------------------------
# Shared scanning
# ---------------------------------------------------------------------------------------------

"""
    find_closer(line, closer, from; escapable) -> Union{Nothing,UnitRange{Int}}

Where `closer` next ends something opened earlier, from byte `from` on. `escapable` skips a closer
preceded by an odd number of backslashes, as a string's quote is.
"""
function find_closer(line::String, closer::String, from::Int; escapable::Bool=false)
    position = from
    while position <= ncodeunits(line)
        found = findnext(closer, line, position)
        found === nothing && return nothing
        escapable || return found
        backslashes = 0
        k = first(found) - 1
        while k >= 1 && codeunit(line, k) == UInt8('\\')
            backslashes += 1
            k -= 1
        end
        iseven(backslashes) && return found
        position = last(found) + 1
    end
    return nothing
end

"""
The line continued from a construct an earlier line opened: the part up to its `closer` coloured
`color`, and the byte the rest starts at — or `nothing` when the construct runs on past this line.
"""
function continue_construct!(runs::Vector{SyntaxRun}, line::String, closer::String, color::Vec4{Float32}; escapable::Bool=false)
    found = find_closer(line, closer, 1; escapable=escapable)
    if found === nothing
        isempty(line) || push!(runs, SyntaxRun(1, line, color))
        return nothing
    end
    push!(runs, SyntaxRun(1, line[1:last(found)], color))
    return last(found) + 1
end

# ---------------------------------------------------------------------------------------------
# Julia
# ---------------------------------------------------------------------------------------------

const JULIA_KEYWORD_KINDS = Set{Tokenize.Tokens.Kind}([
    Tokenize.Tokens.FUNCTION, Tokenize.Tokens.STRUCT, Tokenize.Tokens.MUTABLE, Tokenize.Tokens.END,
    Tokenize.Tokens.RETURN, Tokenize.Tokens.IF, Tokenize.Tokens.ELSE, Tokenize.Tokens.ELSEIF,
    Tokenize.Tokens.FOR, Tokenize.Tokens.WHILE, Tokenize.Tokens.USING, Tokenize.Tokens.IMPORT,
    Tokenize.Tokens.BEGIN, Tokenize.Tokens.LET, Tokenize.Tokens.DO, Tokenize.Tokens.TRY,
    Tokenize.Tokens.CATCH, Tokenize.Tokens.FINALLY, Tokenize.Tokens.MODULE, Tokenize.Tokens.BAREMODULE,
    Tokenize.Tokens.MACRO, Tokenize.Tokens.CONST, Tokenize.Tokens.LOCAL, Tokenize.Tokens.GLOBAL,
    Tokenize.Tokens.ABSTRACT, Tokenize.Tokens.PRIMITIVE, Tokenize.Tokens.QUOTE, Tokenize.Tokens.BREAK,
    Tokenize.Tokens.CONTINUE, Tokenize.Tokens.EXPORT, Tokenize.Tokens.WHERE, Tokenize.Tokens.IN,
    Tokenize.Tokens.ISA, Tokenize.Tokens.TYPE, Tokenize.Tokens.OUTER,
])

const JULIA_STRING_KINDS = Set{Tokenize.Tokens.Kind}([
    Tokenize.Tokens.STRING, Tokenize.Tokens.TRIPLE_STRING, Tokenize.Tokens.CHAR,
    Tokenize.Tokens.CMD, Tokenize.Tokens.TRIPLE_CMD,
])

"""
Operators Tokenize reports that are drawn as plain text rather than as operators: the `.` of field
access and qualified names (colouring it would speckle every `link.distance_m`), `:` (a range or a
symbol, decided by its neighbours), and the type relations `::`, `<:` and `>:`, which are left plain
so that the type after them is what stands out — VSCode's Julia grammar draws them the same way.
"""
const JULIA_PLAIN_OPERATOR_KINDS = Set{Tokenize.Tokens.Kind}([
    Tokenize.Tokens.DOT, Tokenize.Tokens.COLON, Tokenize.Tokens.DECLARATION,
    Tokenize.Tokens.ISSUBTYPE, Tokenize.Tokens.ISSUPERTYPE,
])

"""Tokens after which the next name is a type: `x::T`, `A <: B`, `B >: A`, `where T`."""
const JULIA_TYPE_INTRODUCERS = Set{Tokenize.Tokens.Kind}([
    Tokenize.Tokens.DECLARATION, Tokenize.Tokens.ISSUBTYPE, Tokenize.Tokens.ISSUPERTYPE,
    Tokenize.Tokens.WHERE,
])

"""Names Julia defines as values, drawn as literals are: `nothing`, `π`, `Inf`, `im`, …"""
const JULIA_CONSTANT_NAMES = Set{String}(split(
    "nothing missing undef Inf Inf16 Inf32 Inf64 NaN NaN16 NaN32 NaN64 π pi ℯ im ARGS ENV stdout stderr stdin"))

"""Tokens after which a `:` cannot start a symbol, because it ends a value and the `:` is a range."""
const JULIA_VALUE_END_KINDS = Set{Tokenize.Tokens.Kind}([
    Tokenize.Tokens.IDENTIFIER, Tokenize.Tokens.INTEGER, Tokenize.Tokens.FLOAT, Tokenize.Tokens.RPAREN,
    Tokenize.Tokens.RSQUARE, Tokenize.Tokens.RBRACE, Tokenize.Tokens.END, Tokenize.Tokens.TRUE,
    Tokenize.Tokens.FALSE, Tokenize.Tokens.STRING, Tokenize.Tokens.CHAR,
])

"""What closes each construct a Julia line can leave open, and whether a backslash escapes it."""
const JULIA_OPEN_CONSTRUCTS = Dict{Symbol,Tuple{String,Bool}}(
    :block_comment => ("=#", false),
    :string => ("\"\"\"", true),
    :command => ("```", true),
)

function tokenize_code_line(::Val{:julia}, line::String, entry_state::Symbol)
    runs = SyntaxRun[]
    rest_start = 1
    if haskey(JULIA_OPEN_CONSTRUCTS, entry_state)
        closer, escapable = JULIA_OPEN_CONSTRUCTS[entry_state]
        color = entry_state === :block_comment ? SYNTAX_COLORS.comment : SYNTAX_COLORS.string
        rest_start = continue_construct!(runs, line, closer, color; escapable=escapable)
        rest_start === nothing && return runs, entry_state
    end
    rest_start > ncodeunits(line) && return runs, :code
    offset = rest_start - 1
    rest_runs, exit_state = tokenize_julia_code(rest_start == 1 ? line : line[rest_start:end])
    for (; position, text, color) in rest_runs
        push!(runs, SyntaxRun(position + offset, text, color))
    end
    return runs, exit_state
end

"""
The construct an unterminated token opens — Tokenize reports one as an `ERROR` running to the end
of the line — or `:code` when it opens none that continues (a lone `"` is a typo in progress far
more often than a multi-line string).
"""
function julia_open_construct(token_text::AbstractString)::Symbol
    startswith(token_text, "#=") && return :block_comment
    startswith(token_text, "\"\"\"") && return :string
    startswith(token_text, "```") && return :command
    return :code
end

"""
Julia code from the start of `line` (or of what follows a construct an earlier line closed), with
Tokenize. Returns the runs and the state the line leaves.
"""
function tokenize_julia_code(line::String)
    # Performance guards
    MAX_LINE_LENGTH = 1000  # Skip tokenization for very long lines
    MAX_PROCESSING_TIME = 0.005  # 5ms timeout - very conservative

    plain = (SyntaxRun[], :code)
    length(line) > MAX_LINE_LENGTH && return plain
    isempty(strip(line)) && return plain

    try
        start_time = time()
        tokens = collect(tokenize(line))
        time() - start_time > MAX_PROCESSING_TIME && return plain

        # Positions are byte offsets into `line`, which is what `render_line_from_cache` slices by.
        runs = SyntaxRun[]
        exit_state = :code
        colors = julia_token_colors(tokens)

        for (i, token) in enumerate(tokens)
            time() - start_time > MAX_PROCESSING_TIME && return plain
            (token.startbyte >= 0 && token.endbyte >= token.startbyte) || continue

            # Tokenize reports byte offsets, and `endbyte` is the *last byte* of the token —
            # mid-character whenever the token ends in a multibyte one (θ, —), so it is widened to
            # the start of that character before slicing.
            first_byte = token.startbyte + 1
            token_text = line[first_byte:thisind(line, min(ncodeunits(line), token.endbyte+1))]

            color = colors[i]
            if token.kind == Tokenize.Tokens.ERROR
                exit_state = julia_open_construct(token_text)
                color = exit_state === :block_comment ? SYNTAX_COLORS.comment :
                        (exit_state !== :code || startswith(token_text, "\"")) ? SYNTAX_COLORS.string :
                        SYNTAX_COLORS.text
            end
            color === SYNTAX_COLORS.text || push!(runs, SyntaxRun(first_byte, token_text, color))
        end

        return runs, exit_state
    catch
        return plain
    end
end

"""
    julia_token_colors(tokens) -> Vector{Vec4{Float32}}

The colour of each token of one line, decided from its neighbours, as VSCode's Julia grammar decides
it:

- **Types**: the name a `struct`, `abstract type` or `primitive type` declares; the name after `::`,
  `<:`, `>:` or `where`, and every part of a qualified one (`::DSP.Window`); a name directly followed
  by `{` (`Vector{Float32}`), and every name inside braces opened by a type (`NTuple{3, Float64}`,
  `where {T<:Real}`).
- **Calls**: a name followed by `(`, or by `.(` (a broadcast) — which is also how a definition's
  name is coloured (`function f(x)`, `f(x) = …`).
- **Macros**: `@` and the name after it (`@kwdef`), coloured as calls.
- **Literals**: numbers, `true`/`false`, the constants Julia defines (`JULIA_CONSTANT_NAMES`) and
  symbols (`:name`, a `:` that does not follow a value and is directly followed by a name).
- Keywords, strings, comments and operators by their kind.
"""
function julia_token_colors(tokens)::Vector{Vec4{Float32}}
    K = Tokenize.Tokens
    count = length(tokens)
    colors = fill(SYNTAX_COLORS.text, count)
    skips(kind) = kind == K.WHITESPACE || kind == K.ENDMARKER
    next_index(i) = findnext(t -> !skips(t.kind), tokens, i + 1)
    previous_index(i) = findprev(t -> !skips(t.kind), tokens, i - 1)
    kind_at(i) = i === nothing ? K.ENDMARKER : tokens[i].kind

    type_next = false        # the next name is a type
    declaring = false        # the next name is the type a `struct`/`abstract type` declares
    type_braces = 0          # depth of braces opened by a type, inside which every name is one
    brace_stack = Bool[]     # per open brace: was it a type's

    for i in 1:count
        kind = tokens[i].kind
        skips(kind) && continue
        following = next_index(i)

        if kind == K.IDENTIFIER
            name = tokens[i].val
            is_type = declaring || type_next || type_braces > 0 || kind_at(following) == K.LBRACE
            if name in JULIA_CONSTANT_NAMES && !declaring && !type_next
                colors[i] = SYNTAX_COLORS.number
            elseif is_type
                colors[i] = SYNTAX_COLORS.type_name
            elseif kind_at(following) == K.LPAREN ||
                (kind_at(following) == K.DOT && kind_at(next_index(following)) == K.LPAREN)
                colors[i] = SYNTAX_COLORS.function_call
            end
            # A qualified type goes on being one past its dots (`::Base.Float64`).
            type_next = is_type && kind_at(following) == K.DOT
            declaring = false
        elseif kind == K.AT_SIGN
            colors[i] = SYNTAX_COLORS.function_call
            following !== nothing && following == i + 1 && kind_at(following) == K.IDENTIFIER &&
                (colors[following] = SYNTAX_COLORS.function_call)
        elseif kind == K.COLON && following == i + 1 && kind_at(following) == K.IDENTIFIER &&
            !(kind_at(previous_index(i)) in JULIA_VALUE_END_KINDS)
            colors[i] = SYNTAX_COLORS.number
            colors[following] = SYNTAX_COLORS.number
        elseif kind == K.LBRACE
            opens_type = type_next || (i > 1 && colors[i-1] === SYNTAX_COLORS.type_name) || type_braces > 0
            push!(brace_stack, opens_type)
            opens_type && (type_braces += 1)
            type_next = false
        elseif kind == K.RBRACE
            isempty(brace_stack) || (pop!(brace_stack) && (type_braces -= 1))
        elseif kind in JULIA_KEYWORD_KINDS
            colors[i] = SYNTAX_COLORS.keyword
        elseif kind in JULIA_STRING_KINDS
            colors[i] = SYNTAX_COLORS.string
        elseif kind == K.COMMENT
            colors[i] = SYNTAX_COLORS.comment
        elseif kind == K.INTEGER || kind == K.FLOAT || kind == K.TRUE || kind == K.FALSE
            colors[i] = SYNTAX_COLORS.number
        elseif K.isoperator(kind) && !(kind in JULIA_PLAIN_OPERATOR_KINDS)
            colors[i] = SYNTAX_COLORS.operator
        end

        # What the next name is, from this token: `struct` (or `mutable struct`) and `abstract type`
        # declare one; `::`, `<:`, `>:` and `where` introduce one.
        if kind == K.STRUCT || kind == K.TYPE
            declaring = true
        elseif kind in JULIA_TYPE_INTRODUCERS
            type_next = true
        elseif kind != K.IDENTIFIER && kind != K.LBRACE && kind != K.DOT && kind != K.MUTABLE
            type_next = false
        end
        # A `:` ends a `using`/`import` module path (`import Base: sum` — `sum` is a binding, not a
        # module); until then every name in it is a module, coloured as a type.
        if kind == K.USING || kind == K.IMPORT
            for j in (i+1):count
                kind_at(j) == K.COLON && break
                kind_at(j) == K.IDENTIFIER && (colors[j] = SYNTAX_COLORS.type_name)
            end
        end
    end
    return colors
end

# ---------------------------------------------------------------------------------------------
# C and C++
# ---------------------------------------------------------------------------------------------

const C_KEYWORDS = Set{String}(split("""
    auto break case const continue default do else enum extern for goto if inline register restrict
    return sizeof static struct switch typedef union volatile while _Alignas _Alignof _Atomic
    _Generic _Noreturn _Static_assert _Thread_local alignas alignof static_assert typeof"""))

const CPP_KEYWORDS = union(C_KEYWORDS, Set{String}(split("""
    class namespace template typename public private protected virtual override final new delete
    this using operator try catch throw noexcept constexpr consteval constinit decltype explicit
    friend mutable static_cast dynamic_cast reinterpret_cast const_cast concept requires co_await
    co_return co_yield export import module""")))

"""Built-in type names; a name ending in `_t` (`int16_t`, `size_t`) is taken as a type too."""
const C_TYPE_NAMES = Set{String}(split("""
    void char short int long float double signed unsigned _Bool bool _Complex complex FILE
    wchar_t char8_t char16_t char32_t"""))

const C_CONSTANTS = Set{String}(split("NULL true false nullptr EOF"))

"""Keywords after which a name is the name of a type being declared."""
const C_TYPE_INTRODUCERS = Set{String}(split("struct enum union class"))

const C_OPERATOR_CHARS = Set{Char}("+-*/%=<>!&|^~?")

is_c_identifier_char(c::Char)::Bool = isascii(c) && (isletter(c) || isdigit(c) || c == '_')

"""The byte after any spaces and tabs from `i`."""
function skip_blanks(line::String, i::Int)::Int
    while i <= ncodeunits(line) && (codeunit(line, i) == UInt8(' ') || codeunit(line, i) == UInt8('\t'))
        i += 1
    end
    return i
end

"""The byte of the quote closing the literal opened at `i`, or the last byte when it is not closed."""
function c_literal_end(line::String, i::Int, quote_char::Char)::Int
    k = nextind(line, i)
    while k <= ncodeunits(line)
        c = line[k]
        c == '\\' && (k=nextind(line, nextind(line, k)); continue)
        c == quote_char && return k
        k = nextind(line, k)
    end
    return ncodeunits(line)
end

tokenize_code_line(::Val{:c}, line::String, entry_state::Symbol) = tokenize_c_family(line, entry_state, C_KEYWORDS)
tokenize_code_line(::Val{:cpp}, line::String, entry_state::Symbol) = tokenize_c_family(line, entry_state, CPP_KEYWORDS)

"""
C or C++ by a hand-written scanner — no preprocessing, so a directive is coloured as one and what
it expands to is not seen. The one construct that spans lines is a `/* … */` comment.
"""
function tokenize_c_family(line::String, entry_state::Symbol, keywords::Set{String})
    runs = SyntaxRun[]
    n = ncodeunits(line)
    i = 1
    if entry_state === :block_comment
        i = continue_construct!(runs, line, "*/", SYNTAX_COLORS.comment)
        i === nothing && return runs, :block_comment
    end

    # A directive: `#` first on the line, its name coloured as a keyword and an `#include`'s
    # `<header>` as a string (a quoted one is a string anyway).
    j = skip_blanks(line, i)
    if j <= n && line[j] == '#'
        stop = skip_blanks(line, j + 1)
        name_start = stop
        while stop <= n && is_c_identifier_char(line[stop])
            stop += 1
        end
        push!(runs, SyntaxRun(j, line[j:(stop-1)], SYNTAX_COLORS.keyword))
        i = stop
        k = skip_blanks(line, i)
        if line[name_start:(stop-1)] == "include" && k <= n && line[k] == '<'
            close = findnext('>', line, k)
            last_byte = close === nothing ? n : close
            push!(runs, SyntaxRun(k, line[k:last_byte], SYNTAX_COLORS.string))
            i = last_byte + 1
        end
    end

    previous_word = ""
    while i <= n
        c = line[i]
        if c == '/' && i < n && line[i+1] == '/'
            push!(runs, SyntaxRun(i, line[i:end], SYNTAX_COLORS.comment))
            return runs, :code
        elseif c == '/' && i < n && line[i+1] == '*'
            close = findnext("*/", line, i + 2)
            if close === nothing
                push!(runs, SyntaxRun(i, line[i:end], SYNTAX_COLORS.comment))
                return runs, :block_comment
            end
            push!(runs, SyntaxRun(i, line[i:last(close)], SYNTAX_COLORS.comment))
            i = last(close) + 1
        elseif c == '"' || c == '\''
            last_byte = c_literal_end(line, i, c)
            push!(runs, SyntaxRun(i, line[i:last_byte], SYNTAX_COLORS.string))
            i = last_byte + 1
        elseif isdigit(c) || (c == '.' && i < n && isdigit(line[i+1]))
            # Digits, letters (hex, suffixes), `.`, digit separators and an exponent's sign — after
            # an `e` in decimal, after a `p` in hex (where `e` is a digit).
            is_hex = i < n && c == '0' && line[i+1] in ('x', 'X')
            exponent_marks = is_hex ? ('p', 'P') : ('e', 'E')
            stop = i
            while stop < n
                d = line[stop+1]
                if is_c_identifier_char(d) || d == '.' || d == '\''
                    stop += 1
                elseif (d == '+' || d == '-') && line[stop] in exponent_marks
                    stop += 1
                else
                    break
                end
            end
            push!(runs, SyntaxRun(i, line[i:stop], SYNTAX_COLORS.number))
            i = stop + 1
        elseif isascii(c) && (isletter(c) || c == '_')
            stop = i
            while stop < n && is_c_identifier_char(line[stop+1])
                stop += 1
            end
            word = line[i:stop]
            next_byte = skip_blanks(line, stop + 1)
            color = if word in keywords
                SYNTAX_COLORS.keyword
            elseif previous_word in C_TYPE_INTRODUCERS || word in C_TYPE_NAMES || endswith(word, "_t")
                SYNTAX_COLORS.type_name
            elseif word in C_CONSTANTS
                SYNTAX_COLORS.number
            elseif next_byte <= n && line[next_byte] == '('
                SYNTAX_COLORS.function_call
            else
                nothing
            end
            color === nothing || push!(runs, SyntaxRun(i, word, color))
            previous_word = word
            i = stop + 1
        elseif c in C_OPERATOR_CHARS
            push!(runs, SyntaxRun(i, string(c), SYNTAX_COLORS.operator))
            i += 1
        else
            c == ' ' || c == '\t' || (previous_word = "")
            i = nextind(line, i)
        end
    end
    return runs, :code
end

# ---------------------------------------------------------------------------------------------
# Markdown
# ---------------------------------------------------------------------------------------------

"""
Inside a fenced block, the line state names the fence and the block's own: the marker that opened it
(a closing fence must be of its character and at least as long), the block's language and that
language's state. So a block is coloured as its language, a `/* … */` in it spanning lines as in a
file of its own, and the fence closing it found by the same rule `parse_markdown_blocks` uses.
"""
markdown_fence_state(marker::AbstractString, language::Symbol, inner::Symbol)::Symbol =
    Symbol(join(("fence", marker, language, inner), '\t'))

"""The marker, language and inner state of a fenced block's line state, or `nothing` outside one."""
function markdown_fence_parts(state::Symbol)
    parts = split(String(state), '\t')
    (length(parts) == 4 && parts[1] == "fence") || return nothing
    return (parts[2], Symbol(parts[3]), Symbol(parts[4]))
end

"""
Markdown as `Markdown` draws it: a fence and its info string, the code between fences as its own
language, a heading whole, a rule, the marker of a list item or a quote, and inline a code span
(CommonMark's backtick runs), emphasis, and a link's or an image's text and target.
"""
function tokenize_code_line(::Val{:markdown}, line::String, entry_state::Symbol)
    runs = SyntaxRun[]
    fence = markdown_fence_parts(entry_state)
    if fence !== nothing
        marker, language, inner = fence
        closing = match(MARKDOWN_FENCE_CLOSE, line)
        if closing !== nothing && first(closing[1]) == first(marker) && length(closing[1]) >= length(marker)
            push!(runs, SyntaxRun(1, line, SYNTAX_COLORS.comment))
            return runs, :code
        end
        code_runs, exit_state = tokenize_language_line(language, line, inner)
        return code_runs, markdown_fence_state(marker, language, exit_state)
    end

    opening = match(MARKDOWN_FENCE_OPEN, line)
    if opening !== nothing && !(startswith(opening[2], '`') && occursin('`', opening[3]))
        push!(runs, SyntaxRun(opening.offsets[2], String(opening[2]), SYNTAX_COLORS.comment))
        isempty(opening[3]) || push!(runs, SyntaxRun(opening.offsets[3], String(opening[3]), SYNTAX_COLORS.keyword))
        return runs, markdown_fence_state(opening[2], code_language(opening[3]), :code)
    end

    i = skip_blanks(line, 1)
    rest = SubString(line, i)
    if occursin(r"^#{1,6}(\s|$)", rest)
        push!(runs, SyntaxRun(i, String(rest), SYNTAX_COLORS.keyword))
        return runs, :code
    elseif occursin(r"^([-*_])( *\1){2,} *$", rest)
        push!(runs, SyntaxRun(i, String(rest), SYNTAX_COLORS.comment))
        return runs, :code
    end
    if startswith(rest, '>')
        push!(runs, SyntaxRun(i, ">", SYNTAX_COLORS.operator))
        i = skip_blanks(line, i + 1)
    end
    item = match(r"^([-*+]|\d{1,9}[.)])(\s|$)", SubString(line, i))
    if item !== nothing
        push!(runs, SyntaxRun(i, String(item[1]), SYNTAX_COLORS.operator))
        i += ncodeunits(item[1])
    end
    markdown_inline_runs!(runs, line, i)
    return runs, :code
end

"""The inline runs of `line` from byte `i`: code spans, links and images, emphasis."""
function markdown_inline_runs!(runs::Vector{SyntaxRun}, line::String, i::Int)
    n = ncodeunits(line)
    while i <= n
        c = line[i]
        if c == '\\'
            i = nextind(line, i)
            i <= n && (i = nextind(line, i))
        elseif c == '`'
            opening = findnext(r"`+", line, i)
            closing = findnext(Regex("(?<!`)`{$(length(opening))}(?!`)"), line, last(opening) + 1)
            if closing === nothing
                i = last(opening) + 1
            else
                push!(runs, SyntaxRun(i, line[i:last(closing)], SYNTAX_COLORS.string))
                i = last(closing) + 1
            end
        elseif c == '[' || (c == '!' && i < n && line[i+1] == '[')
            middle = findnext("](", line, i)
            close = middle === nothing ? nothing : findnext(')', line, last(middle) + 1)
            if close === nothing
                i += 1
            else
                push!(runs, SyntaxRun(i, line[i:first(middle)], SYNTAX_COLORS.function_call))
                push!(runs, SyntaxRun(last(middle), line[last(middle):close], SYNTAX_COLORS.type_name))
                i = close + 1
            end
        elseif c == '*' || c == '_'
            marker = i < n && line[i+1] == c ? string(c, c) : string(c)
            after = i + ncodeunits(marker)
            # Opens only before a non-blank, and an underscore only where no word goes on through it
            # (`snake_case` is not emphasis).
            opens = after <= n && !isspace(line[after]) &&
                !(c == '_' && i > 1 && is_c_identifier_char(line[prevind(line, i)]))
            closing = opens ? findnext(marker, line, nextind(line, after)) : nothing
            if closing === nothing
                i = after
            else
                push!(runs, SyntaxRun(i, line[i:last(closing)], SYNTAX_COLORS.number))
                i = last(closing) + 1
            end
        else
            i = nextind(line, i)
        end
    end
    return runs
end
