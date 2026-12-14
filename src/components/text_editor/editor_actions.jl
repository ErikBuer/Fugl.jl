using InteractiveUtils

"""
Apply an editor action to the editor state.
Returns a new EditorState with the action applied.
"""
function apply_editor_action(state::EditorState, action::EditorAction)
    action isa Undo && return apply_undo(state)
    action isa Redo && return apply_redo(state)
    new_state = apply_unrecorded_action(state, action)
    return EditorState(new_state; history=recorded_history(state, new_state, action))
end

"""The state `action` makes, before its history is recorded (`recorded_history`)."""
function apply_unrecorded_action(state::EditorState, action::EditorAction)
    if action isa InsertText
        return apply_insert_text(state, action)
    elseif action isa MoveCursor
        return apply_move_cursor(state, action)
    elseif action isa DeleteText
        return apply_delete_text(state, action)
    elseif action isa ClipboardAction
        return apply_clipboard_action(state, action)
    elseif action isa SelectAll
        return apply_select_all(state, action)
    elseif action isa SelectWord
        return apply_select_word(state, action)
    elseif action isa StartMouseSelection
        return apply_start_mouse_selection(state, action)
    elseif action isa ExtendMouseSelection
        return apply_extend_mouse_selection(state, action)
    else
        return state  # Unknown action, return unchanged state
    end
end

"""
Apply text insertion action.
Returns a new EditorState with the text inserted.
"""
function apply_insert_text(state::EditorState, action::InsertText)
    if action.text == "\b"  # Handle backspace as special case
        return apply_delete_text(state, DeleteText(:backspace))
    end

    # If there's a selection, delete it first (replace selected text)
    new_state = has_selection(state) ? delete_selected_text(state) : state

    # Insert text at cursor position
    lines = get_lines(new_state)
    cursor = new_state.cursor
    new_cursor = cursor

    if cursor.line <= length(lines)
        current_line = lines[cursor.line]
        # Use safe character-based string operations
        chars = collect(current_line)
        line_length = length(chars)

        # Split line safely at cursor position
        cursor_pos = min(cursor.column - 1, line_length)
        before_cursor = if cursor_pos <= 0
            ""
        else
            join(chars[1:cursor_pos])
        end

        after_cursor = if cursor_pos >= line_length
            ""
        else
            join(chars[(cursor_pos+1):end])
        end

        # Create new line with inserted text
        new_line = before_cursor * action.text * after_cursor
        lines[cursor.line] = new_line

        # Update cursor position
        if action.text == "\n"
            # Split line and move cursor to next line
            lines[cursor.line] = before_cursor
            insert!(lines, cursor.line + 1, after_cursor)
            new_cursor = CursorPosition(cursor.line + 1, 1)
        else
            # Move cursor forward by the character length of inserted text
            inserted_char_length = length(collect(action.text))
            new_cursor = CursorPosition(cursor.line, cursor.column + inserted_char_length)
        end
    else
        # Cursor is beyond the text, just append
        new_text = state.text * action.text
        if action.text == "\n"
            new_cursor = CursorPosition(cursor.line + 1, 1)
        else
            # Move cursor forward by the character length of inserted text
            inserted_char_length = length(collect(action.text))
            new_cursor = CursorPosition(cursor.line, cursor.column + inserted_char_length)
        end
        # Return early for append case
        return EditorState(
            new_text,
            new_cursor,
            state.is_focused,
            nothing,  # Clear selection when text changes
            nothing,
            state.cached_lines,  # Keyed by content, so it outlives the edit
            hash(new_text),
            state.cache_id,
            state.scroll_offset_y,
            state.scroll_offset_x
        )
    end

    # Create new state with updated text and cursor
    new_text = join(lines, "\n")
    return EditorState(
        new_text,
        new_cursor,
        state.is_focused,
        nothing,  # Clear selection when text changes
        nothing,
        state.cached_lines,  # Keyed by content, so it outlives the edit
        hash(new_text),
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end

"""
Apply cursor movement action.
Returns a new EditorState with the cursor moved and selection updated if needed.
"""
function apply_move_cursor(state::EditorState, action::MoveCursor)
    lines = get_lines(state)
    cursor = state.cursor

    new_cursor = if action.direction == :left
        if cursor.column > 1
            CursorPosition(cursor.line, cursor.column - 1)
        elseif cursor.line > 1
            prev_line = lines[cursor.line-1]
            CursorPosition(cursor.line - 1, length(collect(prev_line)) + 1)
        else
            cursor  # At beginning of text
        end
    elseif action.direction == :right
        if cursor.line <= length(lines)
            current_line = lines[cursor.line]
            line_length = length(collect(current_line))
            if cursor.column <= line_length
                CursorPosition(cursor.line, cursor.column + 1)
            elseif cursor.line < length(lines)
                CursorPosition(cursor.line + 1, 1)
            else
                cursor  # At end of text
            end
        else
            cursor
        end
    elseif action.direction == :up
        if cursor.line > 1
            prev_line = lines[cursor.line-1]
            prev_line_length = length(collect(prev_line))
            new_column = min(cursor.column, prev_line_length + 1)
            CursorPosition(cursor.line - 1, new_column)
        else
            CursorPosition(1, 1)  # Move to beginning
        end
    elseif action.direction == :down
        if cursor.line < length(lines)
            next_line = lines[cursor.line+1]
            next_line_length = length(collect(next_line))
            new_column = min(cursor.column, next_line_length + 1)
            CursorPosition(cursor.line + 1, new_column)
        else
            # Move to end of last line
            if !isempty(lines)
                last_line = lines[end]
                CursorPosition(length(lines), length(collect(last_line)) + 1)
            else
                CursorPosition(1, 1)
            end
        end
    elseif action.direction == :home
        line_home(lines, cursor)
    elseif action.direction == :end
        if cursor.line <= length(lines)
            current_line = lines[cursor.line]
            CursorPosition(cursor.line, length(collect(current_line)) + 1)
        else
            cursor
        end
    elseif action.direction == :word_left
        word_left(lines, cursor)
    elseif action.direction == :word_right
        word_right(lines, cursor)
    elseif action.direction == :document_start
        CursorPosition(1, 1)
    elseif action.direction == :document_end
        isempty(lines) ? CursorPosition(1, 1) : CursorPosition(length(lines), length(collect(lines[end])) + 1)
    else
        cursor  # Unknown direction
    end

    # A plain left or right with a selection lands on the selection's edge, as in VS Code;
    # every other move goes from the cursor, which is the selection's moving end.
    if !action.select && has_selection(state) && action.direction in (:left, :right)
        range_start, range_end = get_selection_range(state)
        if range_start != range_end
            new_cursor = action.direction == :left ? range_start : range_end
        end
    end

    # Handle text selection
    new_selection_start = state.selection_start
    new_selection_end = state.selection_end

    if action.select
        # Extend or create selection; selection_start is the anchor
        new_selection_start = something(state.selection_start, cursor)
        new_selection_end = new_cursor
        if new_selection_start == new_selection_end
            # Moved back onto the anchor: nothing is selected
            new_selection_start = nothing
            new_selection_end = nothing
        end
    else
        # Clear selection
        new_selection_start = nothing
        new_selection_end = nothing
    end

    return EditorState(
        state.text,
        new_cursor,
        state.is_focused,
        new_selection_start,
        new_selection_end,
        state.cached_lines,  # Keep cache since text didn't change
        state.text_hash,
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end

"""
Apply text deletion action.
Returns a new EditorState with the text deleted.
"""
function apply_delete_text(state::EditorState, action::DeleteText)
    # If there's a selection, delete it regardless of the delete direction
    if has_selection(state)
        return delete_selected_text(state)
    end

    lines = get_lines(state)
    cursor = state.cursor
    new_cursor = cursor

    if action.direction == :backspace
        if cursor.column > 1
            # Delete character before cursor
            current_line = lines[cursor.line]
            chars = collect(current_line)
            char_pos = cursor.column - 1
            if char_pos > 0 && char_pos <= length(chars)
                new_chars = [chars[1:(char_pos-1)]; chars[(char_pos+1):end]]
                lines[cursor.line] = join(new_chars)
                new_cursor = CursorPosition(cursor.line, cursor.column - 1)
            end
        elseif cursor.line > 1
            # Delete newline - merge with previous line
            prev_line = lines[cursor.line-1]
            current_line = lines[cursor.line]
            new_cursor_column = length(collect(prev_line)) + 1
            lines[cursor.line-1] = prev_line * current_line
            deleteat!(lines, cursor.line)
            new_cursor = CursorPosition(cursor.line - 1, new_cursor_column)
        end
    elseif action.direction == :word_backspace
        # Delete backward to start of word
        if cursor.line <= length(lines)
            current_line = lines[cursor.line]
            chars = collect(current_line)
            char_pos = cursor.column - 1

            if char_pos > 0
                # Find start of word
                word_start = char_pos
                # Skip trailing whitespace
                while word_start > 0 && isspace(chars[word_start])
                    word_start -= 1
                end
                # Skip word characters
                while word_start > 0 && !isspace(chars[word_start])
                    word_start -= 1
                end

                # Delete from word_start to cursor
                new_chars = [chars[1:word_start]; chars[(char_pos+1):end]]
                lines[cursor.line] = join(new_chars)
                new_cursor = CursorPosition(cursor.line, word_start + 1)
            end
        end
    elseif action.direction == :word_delete
        # Delete forward to end of word
        if cursor.line <= length(lines)
            current_line = lines[cursor.line]
            chars = collect(current_line)
            char_pos = cursor.column - 1

            if char_pos < length(chars)
                # Find end of word
                word_end = char_pos + 1
                # Skip leading whitespace
                while word_end <= length(chars) && isspace(chars[word_end])
                    word_end += 1
                end
                # Skip word characters
                while word_end <= length(chars) && !isspace(chars[word_end])
                    word_end += 1
                end

                # Delete from cursor to word_end
                new_chars = [chars[1:char_pos]; chars[word_end:end]]
                lines[cursor.line] = join(new_chars)
            end
        end
    elseif action.direction == :line_start
        # Delete from start of line to cursor
        if cursor.line <= length(lines)
            current_line = lines[cursor.line]
            chars = collect(current_line)
            char_pos = cursor.column - 1

            if char_pos > 0
                new_chars = chars[(char_pos+1):end]
                lines[cursor.line] = join(new_chars)
                new_cursor = CursorPosition(cursor.line, 1)
            end
        end
    elseif action.direction == :line_end
        # Delete from cursor to end of line
        if cursor.line <= length(lines)
            current_line = lines[cursor.line]
            chars = collect(current_line)
            char_pos = cursor.column - 1

            if char_pos < length(chars)
                new_chars = chars[1:char_pos]
                lines[cursor.line] = join(new_chars)
            end
        end
    elseif action.direction == :delete
        if cursor.line <= length(lines)
            current_line = lines[cursor.line]
            chars = collect(current_line)
            char_pos = cursor.column - 1
            if char_pos >= 0 && char_pos < length(chars)
                # Delete character at cursor
                new_chars = [chars[1:char_pos]; chars[(char_pos+2):end]]
                lines[cursor.line] = join(new_chars)
            elseif cursor.line < length(lines)
                # Delete newline - merge with next line
                next_line = lines[cursor.line+1]
                lines[cursor.line] = current_line * next_line
                deleteat!(lines, cursor.line + 1)
            end
        end
    end

    # Create new state with updated text and cursor
    new_text = join(lines, "\n")
    return EditorState(
        new_text,
        new_cursor,
        state.is_focused,
        nothing,  # Clear selection when text changes
        nothing,
        state.cached_lines,  # Keyed by content, so it outlives the edit
        hash(new_text),
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end

"""
Apply clipboard action.
Returns a new EditorState with clipboard operations applied.
"""
function apply_clipboard_action(state::EditorState, action::ClipboardAction)
    # Call the utility function to handle the clipboard interaction
    apply_clipboard_action!(state, action)

    if action.action == :copy
        # Copy doesn't change the editor state
        return state
    elseif action.action == :cut
        # Cut deletes the selected text after copying
        if has_selection(state)
            return delete_selected_text(state)
        else
            # Cut the entire current line
            lines = get_lines(state)
            if state.cursor.line <= length(lines) && length(lines) > 1
                # Remove the current line
                deleteat!(lines, state.cursor.line)

                # Adjust cursor position
                new_line = min(state.cursor.line, length(lines))
                new_column = 1

                new_text = join(lines, "\n")
                return EditorState(
                    new_text,
                    CursorPosition(new_line, new_column),
                    state.is_focused,
                    nothing,
                    nothing,
                    state.cached_lines,  # Keyed by content, so it outlives the edit
                    hash(new_text),
                    state.cache_id,
                    state.scroll_offset_y,
                    state.scroll_offset_x
                )
            elseif length(lines) == 1
                # Only one line - clear it
                return EditorState(
                    "",
                    CursorPosition(1, 1),
                    state.is_focused,
                    nothing,
                    nothing,
                    state.cached_lines,
                    hash(""),
                    state.cache_id,
                    0,
                    0.0f0
                )
            end
        end
        return state
    elseif action.action == :paste
        # Get text from clipboard
        clipboard_text = try
            InteractiveUtils.clipboard()
        catch e
            @warn "Failed to get from clipboard: $e"
            ""
        end

        if !isempty(clipboard_text)
            # If there's a selection, delete it first
            new_state = has_selection(state) ? delete_selected_text(state) : state

            # Insert the clipboard text at cursor position
            return apply_insert_text(new_state, InsertText(clipboard_text))
        end

        return state
    end

    return state
end

"""
Apply select all action.
Returns a new EditorState with all text selected.
"""
function apply_select_all(state::EditorState, action::SelectAll)
    lines = get_lines(state)
    if isempty(lines) || (length(lines) == 1 && isempty(lines[1]))
        # No text to select
        return state
    end

    # Set selection from start to end of text
    selection_start = CursorPosition(1, 1)
    last_line = lines[end]
    selection_end = CursorPosition(length(lines), length(collect(last_line)) + 1)

    return EditorState(
        state.text,
        selection_end,  # Move cursor to end
        state.is_focused,
        selection_start,
        selection_end,
        state.cached_lines,
        state.text_hash,
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end

"""
Apply select word action.
Returns a new EditorState with the word at the cursor position selected.
"""
function apply_select_word(state::EditorState, action::SelectWord)
    lines = get_lines(state)
    cursor = action.cursor_position

    if cursor.line <= 0 || cursor.line > length(lines)
        return state
    end

    line_text = lines[cursor.line]
    line_chars = collect(line_text)

    if isempty(line_chars)
        return state
    end

    # Clamp cursor position to line bounds
    char_pos = max(1, min(cursor.column, length(line_chars) + 1))

    # If cursor is at end of line, select the last word
    if char_pos > length(line_chars)
        char_pos = length(line_chars)
    end

    # Find word boundaries
    word_start = char_pos
    word_end = char_pos

    # Expand backwards to find word start
    while word_start > 1 && is_word_char(line_chars[word_start-1])
        word_start -= 1
    end

    # Expand forwards to find word end
    while word_end <= length(line_chars) && is_word_char(line_chars[word_end])
        word_end += 1
    end

    # If we didn't find a word character, select nothing
    if word_start == word_end || !is_word_char(line_chars[word_start])
        return state
    end

    selection_start = CursorPosition(cursor.line, word_start)
    selection_end = CursorPosition(cursor.line, word_end)

    return EditorState(
        state.text,
        selection_end,  # Move cursor to end of selection
        state.is_focused,
        selection_start,
        selection_end,
        state.cached_lines,
        state.text_hash,
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end

"""
Where Home goes on `cursor`'s line: its first non-blank character, or the start of the line when
the cursor is already there (VS Code's smart home).
"""
function line_home(lines::Vector{<:AbstractString}, cursor::CursorPosition)
    cursor.line > length(lines) && return CursorPosition(cursor.line, 1)
    chars = collect(lines[cursor.line])
    first_text = something(findfirst(!isspace, chars), length(chars) + 1)
    return CursorPosition(cursor.line, cursor.column == first_text ? 1 : first_text)
end

"""
The class a character belongs to for word-wise movement: a word moves over one run of word
characters, or one run of punctuation, with any blanks before it. A single punctuation character
next to a word (`foo.bar`, `(x`) is crossed together with that word, as VS Code does.
"""
word_class(c::Char) = isspace(c) ? :space : is_word_char(c) ? :word : :punctuation

"""
Where a word-left move from `cursor` lands: the start of the word before it, skipping blanks. At
the start of a line it goes to the end of the previous one.
"""
function word_left(lines::Vector{<:AbstractString}, cursor::CursorPosition)
    cursor.line > length(lines) && return cursor
    if cursor.column <= 1
        cursor.line == 1 && return cursor
        return CursorPosition(cursor.line - 1, length(collect(lines[cursor.line-1])) + 1)
    end
    chars = collect(lines[cursor.line])
    pos = min(cursor.column - 1, length(chars))  # the character left of the cursor
    while pos > 0 && isspace(chars[pos])
        pos -= 1
    end
    pos == 0 && return CursorPosition(cursor.line, 1)
    if word_class(chars[pos]) == :punctuation && pos > 1 && word_class(chars[pos-1]) == :word
        pos -= 1
    end
    class = word_class(chars[pos])
    while pos > 0 && word_class(chars[pos]) == class
        pos -= 1
    end
    return CursorPosition(cursor.line, pos + 1)
end

"""
Where a word-right move from `cursor` lands: the end of the word after it, skipping blanks. At the
end of a line it goes to the start of the next one.
"""
function word_right(lines::Vector{<:AbstractString}, cursor::CursorPosition)
    cursor.line > length(lines) && return cursor
    chars = collect(lines[cursor.line])
    if cursor.column > length(chars)
        cursor.line == length(lines) && return CursorPosition(cursor.line, length(chars) + 1)
        return CursorPosition(cursor.line + 1, 1)
    end
    pos = max(cursor.column, 1)  # the character right of the cursor
    while pos <= length(chars) && isspace(chars[pos])
        pos += 1
    end
    pos > length(chars) && return CursorPosition(cursor.line, pos)
    if word_class(chars[pos]) == :punctuation && pos < length(chars) && word_class(chars[pos+1]) == :word
        pos += 1
    end
    class = word_class(chars[pos])
    while pos <= length(chars) && word_class(chars[pos]) == class
        pos += 1
    end
    return CursorPosition(cursor.line, pos)
end

"""
Helper function to determine if a character is part of a word
"""
function is_word_char(c::Char)
    return isletter(c) || isdigit(c) || c == '_'
end

"""
Apply start mouse selection action.
Returns a new EditorState with selection started at the given position.
"""
function apply_start_mouse_selection(state::EditorState, action::StartMouseSelection)
    return EditorState(
        state.text,
        action.start_position,  # Move cursor to start position
        state.is_focused,
        nothing,  # Don't create selection yet — wait for drag
        nothing,  # Don't create selection yet — wait for drag
        state.cached_lines,
        state.text_hash,
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end

"""
Apply extend mouse selection action.
Returns a new EditorState with selection extended to the given position.
"""
function apply_extend_mouse_selection(state::EditorState, action::ExtendMouseSelection)
    # Keep the existing selection start, extend to new end position
    selection_start = state.selection_start
    if selection_start === nothing
        # If no selection exists, start one from current cursor
        selection_start = state.cursor
    end

    return EditorState(
        state.text,
        action.end_position,  # Move cursor to end position
        state.is_focused,
        selection_start,
        action.end_position,
        state.cached_lines,
        state.text_hash,
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end
