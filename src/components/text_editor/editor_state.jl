"""
Represents the position of a cursor in the editor.

- `line`: Line number (1-based)
- `column`: Column number (1-based, character position within the line)
"""
struct CursorPosition
    line::Int
    column::Int
end

"""The text, cursor and selection as they were before a step — what an undo puts back."""
struct TextSnapshot
    text::String
    cursor::CursorPosition
    selection_start::Union{CursorPosition,Nothing}
    selection_end::Union{CursorPosition,Nothing}
end

TextSnapshot(state) = TextSnapshot(state.text, state.cursor, state.selection_start, state.selection_end)

"""
The steps behind (`undo`, oldest first) and ahead (`redo`, most recently undone last), and the kind
of edit the latest step is gathering (`run`: `:none` when it is closed). Never mutated.
"""
struct TextHistory
    undo::Vector{TextSnapshot}
    redo::Vector{TextSnapshot}
    run::Symbol
end

TextHistory() = TextHistory(TextSnapshot[], TextSnapshot[], :none)

"""
The menu's part of an `EditorState`: the entry chosen (1-based, clamped to what is offered), whether
Escape put the menu away, and where the pointer was when it last chose an entry — a pointer resting
on the menu then leaves the keys' choice alone, and only one that moves chooses again. Every action
(`apply_editor_action`) starts it afresh, so a menu put away comes back with the next character typed.
"""
struct CompletionChoice
    selected::Int
    dismissed::Bool
    pointer::Union{Nothing,Point2f}
end

CompletionChoice() = CompletionChoice(1, false, nothing)

"""
A stretch of a line drawn in one colour: its first byte (`position`), its `text` and its `color`.
"""
struct SyntaxRun
    position::Int
    text::String
    color::Vec4{Float32}
end

"""
A line of code coloured for drawing.

- `line_text`: The line it colours
- `language`: The language it was read as (`code_language`)
- `entry_state`: Where the line starts lexically — `:code`, or inside a construct an earlier line
  opened (`:block_comment`, `:string`)
- `exit_state`: Where the next line starts
- `runs`: the coloured runs, each a `SyntaxRun`; what lies between them is plain text

What it holds depends on the text, the language and the entry state and on nothing else, which is
what lets it be cached by content (`token_cache_key`) rather than by line number.
"""
struct LineTokenData
    line_text::String
    language::Symbol
    entry_state::Symbol
    exit_state::Symbol
    runs::Vector{SyntaxRun}
end

"""
State for the code editor containing text, cursor position, and cached tokenization.

- `text`: The full text content
- `cursor`: Current cursor position
- `is_focused`: Whether the editor is focused
- `selection_start`: Start position of text selection (if any)
- `selection_end`: End position of text selection (if any)
- `cached_lines`: Tokenized lines, keyed by content (`token_cache_key`)
- `text_hash`: Hash of the text to detect changes
- `history`: The steps undo and redo move through (`text_history.jl`); a state made from text alone
  starts with none
- `completion`: The entry chosen in the completion menu, if one is open (`completion.jl`); every
  action starts it afresh
"""
struct EditorState
    text::String
    cursor::CursorPosition
    is_focused::Bool
    selection_start::Union{CursorPosition,Nothing}
    selection_end::Union{CursorPosition,Nothing}
    cached_lines::Dict{UInt64,LineTokenData}
    text_hash::UInt64
    cache_id::UInt64  # Unique cache ID for render caching
    scroll_offset_y::Int  # Vertical scroll offset in lines (0 = top)
    scroll_offset_x::Float32  # Horizontal scroll offset in pixels (0.0 = left)
    history::TextHistory
    completion::CompletionChoice
end

"""
A state without a history: what the actions build their results with. `apply_editor_action` gives
the result the history it should have, so only code that builds a state outside the actions needs
to carry the history over itself — by the keyword constructor, which does.
"""
EditorState(text::String, cursor::CursorPosition, is_focused::Bool, selection_start, selection_end,
    cached_lines::Dict{UInt64,LineTokenData}, text_hash::UInt64, cache_id::UInt64, scroll_offset_y::Int,
    scroll_offset_x::Float32) =
    EditorState(text, cursor, is_focused, selection_start, selection_end, cached_lines, text_hash, cache_id,
        scroll_offset_y, scroll_offset_x, TextHistory(), CompletionChoice())

"""
Create a new EditorState with old 5-parameter signature (for backward compatibility).
"""
function EditorState(
    text::String,
    cursor::CursorPosition,
    is_focused::Bool,
    cached_lines::Dict{UInt64,LineTokenData},
    text_hash::UInt64
)
    return EditorState(text, cursor, is_focused, nothing, nothing, cached_lines, text_hash, generate_cache_id(), 0, 0.0f0)
end

"""
Create a new EditorState with the given text and cursor at the beginning.
"""
function EditorState(text::String)
    return EditorState(text, CursorPosition(1, 1), false, nothing, nothing, Dict{UInt64,LineTokenData}(), hash(text), generate_cache_id(), 0, 0.0f0)
end

"""
Create a new EditorState from an existing state with keyword-based modifications.
"""
function EditorState(state::EditorState;
    text=state.text,
    cursor=state.cursor,
    is_focused=state.is_focused,
    selection_start=state.selection_start,
    selection_end=state.selection_end,
    cached_lines=state.cached_lines,
    text_hash=state.text_hash,
    scroll_offset_y=state.scroll_offset_y,
    scroll_offset_x=state.scroll_offset_x,
    history=state.history,
    completion=state.completion)
    return EditorState(text, cursor, is_focused, selection_start, selection_end, cached_lines, text_hash, state.cache_id, scroll_offset_y, scroll_offset_x, history, completion)
end

"""
Split text into lines for easier manipulation.
Returns a vector of strings, where each string is a line of text.
"""
function get_lines(state::EditorState)
    return split(state.text, '\n')
end

"""
Split text into lines for easier manipulation.
Returns a vector of strings, where each string is a line of text.
"""
function get_lines(text::String)
    return split(text, '\n')
end

"""
Get the number of lines in the editor.
"""
function get_line_count(state::EditorState)
    return length(get_lines(state))
end

"""
Get the character length of a specific line (1-indexed).
Returns 0 if the line number is out of bounds.
"""
function get_line_length(state::EditorState, line_number::Int)
    lines = get_lines(state)
    if line_number >= 1 && line_number <= length(lines)
        return length(collect(lines[line_number]))  # Use collect for proper Unicode character counting
    end
    return 0
end

"""
Clamp cursor position to valid bounds within the text.
"""
function clamp_cursor(state::EditorState, cursor::CursorPosition)
    lines = get_lines(state)

    # Clamp line to valid range
    line = max(1, min(cursor.line, max(1, length(lines))))

    # Clamp column to valid range for the line
    if line <= length(lines)
        line_length = length(collect(lines[line]))
        column = max(1, min(cursor.column, line_length + 1))
    else
        column = 1
    end

    return CursorPosition(line, column)
end

"""The key a line's tokenization is cached under: everything it depends on."""
token_cache_key(line_text::AbstractString, language::Symbol, entry_state::Symbol)::UInt64 =
    hash(line_text, hash(language, hash(entry_state)))

"""
    get_tokenized_line(state, line_text, language, entry_state) -> LineTokenData

The tokenization of one line, from `state.cached_lines` when that line has been read before in the
same language from the same entry state. The `EditorState` is immutable but its `Dict` is not, and
it is shared by every state derived from this one — edits included, since an entry is keyed by
content and so cannot go stale — which is what lets a keystroke re-read only the line it changed.
"""
function get_tokenized_line(state::EditorState, line_text::AbstractString, language::Symbol, entry_state::Symbol)
    key = token_cache_key(line_text, language, entry_state)
    cached = get(state.cached_lines, key, nothing)
    cached !== nothing && cached.line_text == line_text && cached.language === language &&
        cached.entry_state === entry_state && return cached
    data = tokenize_line(String(line_text), language, entry_state)
    state.cached_lines[key] = data
    return data
end

"""
    tokenized_lines(state, lines, line_range, language) -> Vector{LineTokenData}

The tokenization of `lines[line_range]`, each line read from the state the one before it left —
so a comment or string opened above the range colours the lines inside it. That means walking
from the first line, but every line the walk passes is a cache hit after the first time.

The cache is emptied when it has grown well past the text, which edits make it do (each version
of an edited line is an entry).
"""
function tokenized_lines(state::EditorState, lines::AbstractVector{<:AbstractString},
    line_range::UnitRange{Int}, language::Symbol)::Vector{LineTokenData}
    length(state.cached_lines) > 4 * length(lines) + 256 && empty!(state.cached_lines)
    result = LineTokenData[]
    entry_state = :code
    for line_number in 1:min(last(line_range), length(lines))
        data = get_tokenized_line(state, lines[line_number], language, entry_state)
        line_number >= first(line_range) && push!(result, data)
        entry_state = data.exit_state
    end
    return result
end
