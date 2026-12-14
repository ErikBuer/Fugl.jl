"""
How many steps back an editor keeps.
"""
const TEXT_UNDO_DEPTH = 500

struct Undo <: EditorAction end
struct Redo <: EditorAction end

"""
The kind of edit `action` makes, for grouping keystrokes into steps: `:typing`, `:typing_space`
(whitespace typed, which ends a word but belongs to it), `:deleting`, or `:separate` for an edit
that is always a step of its own.
"""
edit_run_kind(::EditorAction) = :separate
function edit_run_kind(action::InsertText)
    length(action.text) == 1 || return :separate
    action.text == "\n" && return :separate
    return isspace(only(action.text)) ? :typing_space : :typing
end
edit_run_kind(action::DeleteText) = action.direction in (:backspace, :delete) ? :deleting : :separate

"""Whether an edit of kind `kind` continues a step gathering edits of kind `run`."""
continues_run(run::Symbol, kind::Symbol) =
    kind !== :separate && (run === kind || (run === :typing && kind === :typing_space))

"""
The history of `after`, which `action` made from `before`: a changed text records a step (or adds
to the one gathering), a moved cursor closes the step, anything else leaves it as it was.
"""
function recorded_history(before, after, action::EditorAction)::TextHistory
    history = before.history
    if after.text == before.text
        moved = after.cursor != before.cursor || after.selection_start != before.selection_start
        return (moved && history.run !== :none) ? TextHistory(history.undo, history.redo, :none) : history
    end
    kind = edit_run_kind(action)
    next_run = kind === :separate ? :none : kind
    continues_run(history.run, kind) && return TextHistory(history.undo, history.redo, next_run)
    undo = push!(copy(history.undo), TextSnapshot(before))
    length(undo) > TEXT_UNDO_DEPTH && deleteat!(undo, 1:(length(undo)-TEXT_UNDO_DEPTH))
    return TextHistory(undo, TextSnapshot[], next_run)
end

"""`state` showing `snapshot`, with `history`."""
restored_state(state, snapshot::TextSnapshot, history::TextHistory) =
    EditorState(state; text=snapshot.text, cursor=snapshot.cursor, selection_start=snapshot.selection_start,
        selection_end=snapshot.selection_end, text_hash=hash(snapshot.text), history=history)

"""Step back one step; the state unchanged when there is none."""
function apply_undo(state)
    history = state.history
    isempty(history.undo) && return state
    redo = push!(copy(history.redo), TextSnapshot(state))
    return restored_state(state, last(history.undo), TextHistory(history.undo[1:(end-1)], redo, :none))
end

"""Step forward over the last undo; the state unchanged when there is none."""
function apply_redo(state)
    history = state.history
    isempty(history.redo) && return state
    undo = push!(copy(history.undo), TextSnapshot(state))
    return restored_state(state, last(history.redo), TextHistory(undo, history.redo[1:(end-1)], :none))
end

"""Whether there is a step to undo / to redo."""
can_undo(state) = !isempty(state.history.undo)
can_redo(state) = !isempty(state.history.redo)
