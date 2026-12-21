"""
Something that knows how words are spelled. Fugl draws what it says and offers its corrections; what
it is — the system's own spell checker, a word list — is the application's. A checker answers three:

- `spelled_correctly(checker, word)::Bool`
- `spelling_suggestions(checker, word)::Vector{String}`, best first
- `learn_word!(checker, word)`, after which the word is spelled correctly

Every answer is asked on the thread that draws, and asked once per word: `misspelled` keeps them.
"""
abstract type SpellChecker end

"""
    AnySpellChecker(checker)

A spell checker of any type, asked through `Callback`s compiled for its own type when it is wrapped —
as `AnyView` holds a view — so an editor holding one asks it by static calls, which `juliac --trim`
needs. Editors wrap what they are given. Its answers are cached under the checker it wraps
(`spelling_identity`), since an editor is rebuilt, and wraps again, every frame.
"""
struct AnySpellChecker <: SpellChecker
    checker::Any
    spelled_correctly::Callback{Bool,Tuple{String}}
    suggestions::Callback{Vector{String},Tuple{String}}
    learn::Callback{Nothing,Tuple{String}}
end

AnySpellChecker(checker::AnySpellChecker) = checker
AnySpellChecker(checker::C) where {C<:SpellChecker} = AnySpellChecker(checker,
    Callback{Bool,Tuple{String}}(word -> spelled_correctly(checker, word)),
    Callback{Vector{String},Tuple{String}}(word -> spelling_suggestions(checker, word)),
    Callback{Nothing,Tuple{String}}(word -> learn_word!(checker, word)))

Base.convert(::Type{AnySpellChecker}, checker::SpellChecker) = AnySpellChecker(checker)
Base.convert(::Type{AnySpellChecker}, checker::AnySpellChecker) = checker

spelled_correctly(checker::AnySpellChecker, word::AbstractString)::Bool = checker.spelled_correctly(String(word))
spelling_suggestions(checker::AnySpellChecker, word::AbstractString)::Vector{String} = checker.suggestions(String(word))
learn_word!(checker::AnySpellChecker, word::AbstractString) = checker.learn(String(word))

"""The checker whose answers these are: the one wrapped, for a wrapper."""
spelling_identity(checker::SpellChecker) = checker
spelling_identity(checker::AnySpellChecker) = checker.checker

"""A checker spelling exactly the words it holds, for tests and for a fixed vocabulary."""
struct WordListSpellChecker <: SpellChecker
    words::Set{String}
end

spelled_correctly(checker::WordListSpellChecker, word::AbstractString)::Bool = word in checker.words
spelling_suggestions(checker::WordListSpellChecker, word::AbstractString)::Vector{String} =
    sort!([candidate for candidate in checker.words if startswith(candidate, first(word, 1))])
learn_word!(checker::WordListSpellChecker, word::AbstractString) = (push!(checker.words, String(word)); nothing)

"""Every checker's answers so far, by word."""
const SPELLING_ANSWERS = IdDict{Any,Dict{String,Bool}}()

"""
Bumped whenever a checker's answers may have changed (a word learnt), so a drawing cached with the
underlines of the time is drawn again.
"""
const SPELLING_GENERATION = Ref(0)

spelling_generation()::Int = SPELLING_GENERATION[]

function misspelled(checker::SpellChecker, word::AbstractString)::Bool
    answers = get!(() -> Dict{String,Bool}(), SPELLING_ANSWERS, spelling_identity(checker))
    return !get!(() -> spelled_correctly(checker, word), answers, String(word))
end

"""`learn_word!`, and the answers and drawings that said otherwise forgotten."""
function learn_spelling!(checker::SpellChecker, word::AbstractString)
    learn_word!(checker, word)
    delete!(get(SPELLING_ANSWERS, spelling_identity(checker), Dict{String,Bool}()), String(word))
    SPELLING_GENERATION[] += 1
    return nothing
end

"""
    spelling_words(line) -> Vector{UnitRange{Int}}

The words of `line` to be checked, as the characters (1-based) each spans: runs of letters, an
apostrophe allowed between two. Not checked: a single letter, a word in capitals (`SDR`) or with a
capital inside it (`JuliaC`), a word touching a digit or an underscore (`x1`, `max_len`), a LaTeX
name (`\\gamma`), anything between backticks, and a chunk holding an address (`https://…`, `a@b`).
"""
function spelling_words(line::AbstractString)::Vector{UnitRange{Int}}
    characters = collect(line)
    count = length(characters)
    words = UnitRange{Int}[]
    in_code = false
    i = 1
    while i <= count
        c = characters[i]
        if c == '`'
            in_code = !in_code
            i += 1
        elseif isspace(c) || in_code
            i += 1
        else
            # One chunk between spaces (and backticks).
            chunk_end = i
            while chunk_end < count && !isspace(characters[chunk_end+1]) && characters[chunk_end+1] != '`'
                chunk_end += 1
            end
            chunk = String(characters[i:chunk_end])
            if !(occursin("://", chunk) || occursin('@', chunk) || startswith(chunk, "www."))
                append_chunk_words!(words, characters, i, chunk_end)
            end
            i = chunk_end + 1
        end
    end
    return words
end

function append_chunk_words!(words::Vector{UnitRange{Int}}, characters::Vector{Char}, from::Int, to::Int)
    is_apostrophe(c::Char) = c == '\'' || c == '’'
    i = from
    while i <= to
        if !isletter(characters[i])
            i += 1
            continue
        end
        stop = i
        while stop < to && (isletter(characters[stop+1]) ||
                            (is_apostrophe(characters[stop+1]) && stop + 1 < to && isletter(characters[stop+2])))
            stop += 1
        end
        before = i > 1 ? characters[i-1] : ' '
        after = stop < length(characters) ? characters[stop+1] : ' '
        touches_code = isdigit(before) || isdigit(after) || before == '_' || after == '_' || before == '\\'
        capitals = any(isuppercase, characters[i+1:stop])
        if stop > i && !touches_code && !capitals
            push!(words, i:stop)
        end
        i = stop + 1
    end
    return words
end

"""
    misspelled_words(checker, line; caret_column=nothing) -> Vector{UnitRange{Int}}

The words of `line` `checker` says are misspelled. A word the caret is in or just after
(`caret_column`) is left alone: it is still being typed.
"""
function misspelled_words(checker::SpellChecker, line::AbstractString;
    caret_column::Union{Nothing,Int}=nothing)::Vector{UnitRange{Int}}
    characters = collect(line)
    return [word for word in spelling_words(line)
            if !(caret_column !== nothing && first(word) <= caret_column <= last(word) + 1) &&
               misspelled(checker, String(characters[word]))]
end

"""
    draw_misspellings(checker, state, line_number, line, font, text_left, baseline, size_points,
        color, visible_left, visible_right, projection_matrix)

A wavy line under each misspelled word of one line of a text editor laid out from `text_left` (the
line's first character, scrolled) with its baseline at `baseline`, skipping words not wholly within
`visible_left … visible_right`.
"""
function draw_misspellings(checker::SpellChecker, state::EditorState, line_number::Int, line::AbstractString,
    font, text_left::Float32, baseline::Float32, size_points::Real, color::Vec4{Float32},
    visible_left::Float32, visible_right::Float32, projection_matrix::Mat4{Float32})
    caret = state.is_focused && state.cursor.line == line_number ? state.cursor.column : nothing
    for word in misspelled_words(checker, line; caret_column=caret)
        word_left = text_left + measure_word_width_cached(font, first(line, first(word) - 1), size_points)
        word_right = text_left + measure_word_width_cached(font, first(line, last(word)), size_points)
        visible_left <= word_left && word_right <= visible_right || continue
        draw_wavy_underline(Float32(word_left), Float32(word_right), baseline + Float32(size_points) * 0.22f0,
            Float32(size_points), color, projection_matrix)
    end
    return nothing
end

"""A wavy line from `left` to `right` along `y`, its waves in proportion to the text's `size_points`."""
function draw_wavy_underline(left::Float32, right::Float32, y::Float32, size_points::Float32, color::Vec4{Float32},
    projection_matrix::Mat4{Float32})
    step = max(1.5f0, size_points * 0.15f0)
    amplitude = step * 0.6f0
    points = Point2f[]
    x = left
    up = true
    while x < right
        push!(points, Point2f(x, up ? y - amplitude : y + amplitude))
        x += step
        up = !up
    end
    push!(points, Point2f(right, up ? y - amplitude : y + amplitude))
    draw_line(points, color, max(1.0f0, size_points * 0.07f0), SOLID, projection_matrix)
    return nothing
end

"""
Corrections for the misspelled word the caret is in, through the completion menu: the checker's
suggestions, then "Add to dictionary". Only with the caret *inside* the word — moved there, or the
word clicked — never at its end, where it is still being typed.
"""
struct SpellingCompletion <: CompletionSource
    checker::AnySpellChecker
end

function completion_candidates(source::SpellingCompletion, line::AbstractString, column::Int)
    characters = collect(line)
    index = findfirst(word -> first(word) < column <= last(word), spelling_words(line))
    index === nothing && return nothing
    columns = spelling_words(line)[index]
    word = String(characters[columns])
    misspelled(source.checker, word) || return nothing
    checker = source.checker
    items = [CompletionItem("", suggestion) for suggestion in spelling_suggestions(checker, word)]
    push!(items, CompletionItem("Add “$(word)” to dictionary", ""; on_accept=() -> learn_spelling!(checker, word)))
    return (columns, items)
end

"""
    completion_source(completion, spelling) -> Union{Nothing, CompletionSource}

What an editor's menu asks: its own `completion`, then corrections from `spelling` — either may be
`nothing`.
"""
completion_source(completion::Union{Nothing,CompletionSource}, spelling::Union{Nothing,SpellChecker})::Union{Nothing,AnyCompletionSource} =
    spelling === nothing ? (completion === nothing ? nothing : AnyCompletionSource(completion)) :
    completion === nothing ? AnyCompletionSource(SpellingCompletion(spelling)) :
    AnyCompletionSource(CompletionSources(AnyCompletionSource[completion, SpellingCompletion(spelling)]))
