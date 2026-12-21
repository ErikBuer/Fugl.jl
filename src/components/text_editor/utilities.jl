using Tokenize

"""
Abstract base type for text editor components.
Both CodeEditor and TextBox inherit from this type.
"""
abstract type AbstractTextEditorView <: AbstractView end

"""
Render a line using cached tokenization data with optimized batched rendering.
"""
function render_line_from_cache(
    line_data::LineTokenData,
    font,
    x::Float32,
    y::Float32,
    size_points::Real,
    projection_matrix;
    visible_width::Union{Float32,Nothing}=nothing,
    start_x::Union{Float32,Nothing}=nothing,
    clip_bounds_points::Union{Rectangle,Nothing}=nothing
)
    current_x = x
    current_pos = 1  # a byte offset, as the token positions are
    line = line_data.line_text
    default_color = SYNTAX_COLORS.text

    # Calculate culling boundaries if provided
    cull_enabled = visible_width !== nothing && start_x !== nothing
    min_x = cull_enabled ? start_x : -Inf32
    max_x = cull_enabled ? start_x + visible_width : Inf32

    # Sort token data by position
    sorted_tokens = sort(line_data.runs, by=run -> run.position)

    for (; position, text, color) in sorted_tokens
        # Fill any gap with default color
        if position > current_pos
            gap = line[current_pos:prevind(line, position)]
            if !isempty(gap)
                gap_width = measure_word_width_cached(font, gap, size_points)
                # Only draw if within visible bounds
                if !cull_enabled || (current_x < max_x && current_x + gap_width > min_x)
                    draw_text(font, gap, current_x, y, size_points, projection_matrix, default_color; clip_bounds_points=clip_bounds_points)
                end
                current_x += gap_width
            end
        end

        # Draw the token
        if !isempty(text)
            text_width = measure_word_width_cached(font, text, size_points)
            # Only draw if within visible bounds
            if !cull_enabled || (current_x < max_x && current_x + text_width > min_x)
                draw_text(font, text, current_x, y, size_points, projection_matrix, color; clip_bounds_points=clip_bounds_points)
            end
            current_x += text_width
        end

        current_pos = position + ncodeunits(text)
    end

    # Handle any remaining text
    if current_pos <= ncodeunits(line)
        remaining = line[current_pos:end]
        if !isempty(remaining)
            remaining_width = measure_word_width_cached(font, remaining, size_points)
            # Only draw if within visible bounds
            if !cull_enabled || (current_x < max_x && current_x + remaining_width > min_x)
                draw_text(font, remaining, current_x, y, size_points, projection_matrix, default_color; clip_bounds_points=clip_bounds_points)
            end
        end
    end
end

"""
Apply cursor movement action.
"""
function apply_move_cursor!(state::EditorState, action::MoveCursor)
    lines = get_lines(state)
    cursor = state.cursor

    if action.direction == :left
        if cursor.column > 1
            state.cursor = CursorPosition(cursor.line, cursor.column - 1)
        elseif cursor.line > 1
            # Move to end of previous line
            prev_line_char_length = length(collect(lines[cursor.line-1]))
            state.cursor = CursorPosition(cursor.line - 1, prev_line_char_length + 1)
        end
    elseif action.direction == :right
        current_line_char_length = cursor.line <= length(lines) ? length(collect(lines[cursor.line])) : 0
        if cursor.column <= current_line_char_length
            state.cursor = CursorPosition(cursor.line, cursor.column + 1)
        elseif cursor.line < length(lines)
            # Move to beginning of next line
            state.cursor = CursorPosition(cursor.line + 1, 1)
        end
    elseif action.direction == :up
        if cursor.line > 1
            prev_line_length = length(lines[cursor.line-1])
            new_column = min(cursor.column, prev_line_length + 1)
            state.cursor = CursorPosition(cursor.line - 1, new_column)
        end
    elseif action.direction == :down
        if cursor.line < length(lines)
            next_line_length = length(lines[cursor.line+1])
            new_column = min(cursor.column, next_line_length + 1)
            state.cursor = CursorPosition(cursor.line + 1, new_column)
        end
    elseif action.direction == :home
        state.cursor = CursorPosition(cursor.line, 1)
    elseif action.direction == :end
        if cursor.line <= length(lines)
            line_length = length(lines[cursor.line])
            state.cursor = CursorPosition(cursor.line, line_length + 1)
        end
    elseif action.direction == :word_left
        # Move to beginning of current or previous word
        state.cursor = find_word_boundary(state, cursor, :left)
    elseif action.direction == :word_right
        # Move to beginning of next word
        state.cursor = find_word_boundary(state, cursor, :right)
    elseif action.direction == :document_start
        state.cursor = CursorPosition(1, 1)
    elseif action.direction == :document_end
        if !isempty(lines)
            last_line_length = length(lines[end])
            state.cursor = CursorPosition(length(lines), last_line_length + 1)
        else
            state.cursor = CursorPosition(1, 1)
        end
    end
end

"""
Apply delete text action.
"""
function apply_delete_text!(state::EditorState, action::DeleteText)
    lines = get_lines(state)
    cursor = state.cursor

    if action.direction == :backspace
        if cursor.column > 1
            # Delete character before cursor using safe Unicode indexing
            current_line = lines[cursor.line]
            line_before = safe_substring(current_line, 1, cursor.column - 2)
            line_after = safe_substring_to_end(current_line, cursor.column)
            new_line = line_before * line_after
            lines[cursor.line] = new_line
            state.cursor = CursorPosition(cursor.line, cursor.column - 1)
        elseif cursor.line > 1
            # Merge with previous line
            prev_line = lines[cursor.line-1]
            current_line = lines[cursor.line]
            lines[cursor.line-1] = prev_line * current_line
            deleteat!(lines, cursor.line)
            # Use character length, not byte length
            prev_line_char_length = length(collect(prev_line))
            state.cursor = CursorPosition(cursor.line - 1, prev_line_char_length + 1)
        end
    elseif action.direction == :delete
        if cursor.line <= length(lines)
            current_line = lines[cursor.line]
            chars = collect(current_line)
            line_length = length(chars)

            if cursor.column <= line_length
                # Delete character at cursor using safe Unicode indexing
                before_cursor = if cursor.column <= 1
                    ""
                else
                    join(chars[1:cursor.column-1])
                end

                after_cursor = if cursor.column >= line_length
                    ""
                else
                    join(chars[cursor.column+1:end])
                end

                new_line = before_cursor * after_cursor
                lines[cursor.line] = new_line
            elseif cursor.line < length(lines)
                # Merge with next line
                next_line = lines[cursor.line+1]
                lines[cursor.line] = current_line * next_line
                deleteat!(lines, cursor.line + 1)
            end
        end
    elseif action.direction == :word_backspace
        # Delete word backward
        new_cursor = find_word_boundary(state, cursor, :left)
        delete_range!(state, new_cursor, cursor)
        state.cursor = new_cursor
    elseif action.direction == :word_delete
        # Delete word forward
        new_cursor = find_word_boundary(state, cursor, :right)
        delete_range!(state, cursor, new_cursor)
    elseif action.direction == :line_start
        # Delete from cursor to start of line
        new_cursor = CursorPosition(cursor.line, 1)
        delete_range!(state, new_cursor, cursor)
        state.cursor = new_cursor
    elseif action.direction == :line_end
        # Delete from cursor to end of line
        if cursor.line <= length(lines)
            line_length = length(lines[cursor.line])
            new_cursor = CursorPosition(cursor.line, line_length + 1)
            delete_range!(state, cursor, new_cursor)
        end
    end

    # Update the text and invalidate cache
    new_text = join(lines, "\n")
    update_text!(state, new_text)
end

"""
Apply clipboard action with platform-specific clipboard access.
"""
function apply_clipboard_action!(state::EditorState, action::ClipboardAction)
    if action.action == :copy
        text_to_copy = get_selected_text_or_line(state)
        if !isempty(text_to_copy)
            copy_to_clipboard(text_to_copy)
        end
    elseif action.action == :cut
        text_to_copy = get_selected_text_or_line(state)
        if !isempty(text_to_copy)
            copy_to_clipboard(text_to_copy)
            # Cut operation will be handled by the apply_clipboard_action in editor_actions.jl
        end
    elseif action.action == :paste
        # Paste operation will be handled by the apply_clipboard_action in editor_actions.jl
    end
end

"""
Get the currently selected text, or the current line if no text is selected.
"""
function get_selected_text_or_line(state::EditorState)::String
    if has_selection(state)
        return get_selected_text(state)
    else
        # Copy the entire current line
        lines = get_lines(state)
        if state.cursor.line <= length(lines)
            return lines[state.cursor.line]
        end
    end
    return ""
end

"""
Put text on the system clipboard, through GLFW: Julia's own `clipboard` starts a process
(`pbcopy`, `xclip`), which `juliac --trim` cannot compile. Does nothing without GLFW, as in a
headless render.
"""
function copy_to_clipboard(text::String)
    GLFW.is_initialized() || return
    try
        GLFW.SetClipboardString(GLFW.Window(C_NULL), text)
    catch e
        @warn "Failed to copy to clipboard" exception = e
    end
    return
end

"""
The text on the system clipboard, through GLFW; `""` when there is none or without GLFW.
"""
function get_from_clipboard()::String
    GLFW.is_initialized() || return ""
    try
        return GLFW.GetClipboardString(GLFW.Window(C_NULL))
    catch e
        @warn "Failed to get from clipboard" exception = e
        return ""
    end
end

"""
Find word boundary for word-based movement.
"""
function find_word_boundary(state::EditorState, cursor::CursorPosition, direction::Symbol)
    lines = get_lines(state)

    if cursor.line > length(lines)
        return cursor
    end

    current_line = lines[cursor.line]

    if direction == :left
        # Move left to find start of current or previous word
        pos = min(cursor.column - 1, length(current_line))

        # Skip whitespace
        while pos > 0 && isspace(current_line[pos])
            pos -= 1
        end

        # Skip non-whitespace (the word)
        while pos > 0 && !isspace(current_line[pos])
            pos -= 1
        end

        return CursorPosition(cursor.line, pos + 1)
    else  # :right
        # Move right to find start of next word
        pos = min(cursor.column, length(current_line))

        # Skip current word
        while pos <= length(current_line) && !isspace(current_line[pos])
            pos += 1
        end

        # Skip whitespace
        while pos <= length(current_line) && isspace(current_line[pos])
            pos += 1
        end

        return CursorPosition(cursor.line, pos)
    end
end

"""
Delete text between two cursor positions.
"""
function delete_range!(state::EditorState, start_cursor::CursorPosition, end_cursor::CursorPosition)
    lines = get_lines(state)

    if start_cursor.line == end_cursor.line
        # Same line deletion using safe Unicode indexing
        current_line = lines[start_cursor.line]
        start_col = min(start_cursor.column, end_cursor.column)
        end_col = max(start_cursor.column, end_cursor.column)

        line_before = safe_substring(current_line, 1, start_col - 1)
        line_after = safe_substring_to_end(current_line, end_col)
        new_line = line_before * line_after
        lines[start_cursor.line] = new_line
    else
        # Multi-line deletion (for future enhancement)
        # For now, just handle single-line cases
    end
end

"""
Convert a GLFW key event to an EditorAction.
"""
function key_event_to_action(key_event::KeyEvent)
    key = key_event.key
    mods = key_event.mods

    # Check for modifier keys
    shift_held = (mods & GLFW.MOD_SHIFT) != 0
    ctrl_held = (mods & GLFW.MOD_CONTROL) != 0
    cmd_held = (mods & GLFW.MOD_SUPER) != 0  # Command key on Mac
    alt_held = (mods & GLFW.MOD_ALT) != 0  # Option key on Mac

    # On Linux/Windows, use Ctrl for command operations; on Mac use Cmd
    # For now, accept either Ctrl or Cmd for clipboard operations
    command_key = ctrl_held || cmd_held

    # Movement actions - compare with integer values
    if key == Int(GLFW.KEY_LEFT)
        if cmd_held
            return MoveCursor(:home, shift_held)  # Command+Left = Home
        elseif ctrl_held || alt_held
            return MoveCursor(:word_left, shift_held)  # Ctrl/Option+Left = Word left
        else
            return MoveCursor(:left, shift_held)  # Simple left
        end
    elseif key == Int(GLFW.KEY_RIGHT)
        if cmd_held
            return MoveCursor(:end, shift_held)  # Command+Right = End
        elseif ctrl_held || alt_held
            return MoveCursor(:word_right, shift_held)  # Ctrl/Option+Right = Word right
        else
            return MoveCursor(:right, shift_held)  # Simple right
        end
    elseif key == Int(GLFW.KEY_UP)
        if cmd_held
            return MoveCursor(:document_start, shift_held)  # Command+Up = Document start
        else
            return MoveCursor(:up, shift_held)
        end
    elseif key == Int(GLFW.KEY_DOWN)
        if cmd_held
            return MoveCursor(:document_end, shift_held)  # Command+Down = Document end
        else
            return MoveCursor(:down, shift_held)
        end
    elseif key == Int(GLFW.KEY_HOME)
        return MoveCursor(:home, shift_held)
    elseif key == Int(GLFW.KEY_END)
        return MoveCursor(:end, shift_held)

        # Delete actions
    elseif key == Int(GLFW.KEY_BACKSPACE)
        if ctrl_held || alt_held
            return DeleteText(:word_backspace)  # Ctrl/Option+Backspace = Delete word backward
        elseif cmd_held
            return DeleteText(:line_start)  # Cmd+Backspace = Delete to line start
        else
            return DeleteText(:backspace)  # Simple backspace
        end
    elseif key == Int(GLFW.KEY_DELETE)
        if ctrl_held || alt_held
            return DeleteText(:word_delete)  # Ctrl/Option+Delete = Delete word forward
        elseif cmd_held
            return DeleteText(:line_end)  # Cmd+Delete = Delete to line end
        else
            return DeleteText(:delete)  # Simple delete
        end

        # Special character insertions
    elseif key == Int(GLFW.KEY_ENTER)
        return InsertText("\n")
    elseif key == Int(GLFW.KEY_TAB) && !shift_held
        return InsertText("    ")  # 4 spaces for tab

    # Clipboard actions (use command_key to support both Ctrl and Cmd)
    elseif key == Int(GLFW.KEY_C) && command_key
        return ClipboardAction(:copy)
    elseif key == Int(GLFW.KEY_X) && command_key
        return ClipboardAction(:cut)
    elseif key == Int(GLFW.KEY_V) && command_key
        return ClipboardAction(:paste)
    elseif key == Int(GLFW.KEY_A) && command_key
        return SelectAll()
    elseif key == Int(GLFW.KEY_Z) && command_key
        return shift_held ? Redo() : Undo()
    elseif key == Int(GLFW.KEY_Y) && command_key
        return Redo()
    end

    return nothing  # Unknown key event
end

"""
Safely get a substring using character-based indexing instead of byte indexing.
This handles Unicode characters correctly.
"""
function safe_substring(text::AbstractString, start_char::Int, end_char::Int)
    try
        chars = collect(text)
        total_chars = length(chars)

        # Clamp indices to valid range
        start_idx = max(1, min(start_char, total_chars + 1))
        end_idx = max(0, min(end_char, total_chars))

        if start_idx > end_idx
            return ""
        else
            return join(chars[start_idx:end_idx])
        end
    catch e
        @warn "Error in safe_substring, returning empty string" exception = (e, catch_backtrace())
        return ""
    end
end

"""
Safely get a substring from start to end of string using character indexing.
"""
function safe_substring_to_end(text::AbstractString, start_char::Int)
    try
        chars = collect(text)
        total_chars = length(chars)
        start_idx = max(1, min(start_char, total_chars + 1))

        if start_idx > total_chars
            return ""
        else
            return join(chars[start_idx:end])
        end
    catch e
        @warn "Error in safe_substring_to_end, returning empty string" exception = (e, catch_backtrace())
        return ""
    end
end

"""
Get the character length of a string (not byte length).
"""
function char_length(text::AbstractString)
    try
        return length(collect(text))
    catch
        return 0
    end
end

"""
Convert mouse coordinates to cursor position within a text editor component.
This is a generic function that works for both CodeEditor and TextBox.
"""
function mouse_to_cursor_position(
    editor_state::EditorState,
    font,
    size_points::Real,
    padding::Float32,
    mouse_x::Float32,
    mouse_y::Float32,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32;
    text_inset_x::Float32=0.0f0  # what sits left of the text inside the padding: a line-number gutter
)::CursorPosition
    # Calculate which line the mouse is on
    text_start_y = y + size_points + padding
    line_height = Float32(size_points * 1.2)

    lines = get_lines(editor_state)

    # Calculate line number (1-based), accounting for vertical scroll
    # We need to account for the fact that text is rendered at the baseline
    # The first line starts at text_start_y, so we adjust accordingly
    relative_y = Float32(mouse_y) - (text_start_y - size_points / 2)  # Adjust to center of first line
    visible_line_index = max(1, Int(round(relative_y / line_height)) + 1)

    # Account for vertical scroll offset
    line_number = visible_line_index + editor_state.scroll_offset_y
    line_number = max(1, min(length(lines), line_number))

    # If we have no lines, return cursor at (1,1)
    if isempty(lines)
        return CursorPosition(1, 1)
    end

    # Get the line text
    if line_number > length(lines)
        # Mouse is below all text, put cursor at end of last line
        line_text = lines[end]
        line_number = length(lines)
    else
        line_text = lines[line_number]
    end

    # Calculate which character position the mouse is on
    text_start_x = x + padding + text_inset_x
    # Account for horizontal scroll offset - when scrolled right, we need to add the offset
    relative_x = Float32(mouse_x) - text_start_x + editor_state.scroll_offset_x

    # If mouse is before the text starts (accounting for scroll), put cursor at beginning of line
    if relative_x <= 0
        return CursorPosition(line_number, 1)
    end

    # Find the character position by measuring text width
    current_x = 0.0f0
    column = 1

    # Convert string to characters for proper Unicode handling
    chars = collect(line_text)

    for (i, char) in enumerate(chars)
        # Measure width of this character
        char_width = measure_word_width_cached(font, string(char), size_points)

        # If we're past the halfway point of this character, cursor goes after it
        if relative_x <= current_x + char_width / 2
            break
        end

        current_x += char_width
        column = i + 1
    end

    # Ensure column is within bounds
    column = min(column, length(chars) + 1)

    return CursorPosition(line_number, column)
end

"""
Check if there is an active text selection.
"""
function has_selection(state::EditorState)::Bool
    return state.selection_start !== nothing && state.selection_end !== nothing
end

"""
Get the selection range in a normalized form (start <= end).
Returns (start_pos, end_pos) or (nothing, nothing) if no selection.
"""
function get_selection_range(state::EditorState)::Tuple{Union{CursorPosition,Nothing},Union{CursorPosition,Nothing}}
    if !has_selection(state)
        return (nothing, nothing)
    end

    start_pos = state.selection_start
    end_pos = state.selection_end

    # Normalize selection so start <= end
    if compare_cursor_positions(start_pos, end_pos) > 0
        start_pos, end_pos = end_pos, start_pos
    end

    return (start_pos, end_pos)
end

"""
Compare two cursor positions. Returns:
- -1 if pos1 < pos2
- 0 if pos1 == pos2  
- 1 if pos1 > pos2
"""
function compare_cursor_positions(pos1::CursorPosition, pos2::CursorPosition)::Int
    if pos1.line < pos2.line
        return -1
    elseif pos1.line > pos2.line
        return 1
    else  # Same line
        if pos1.column < pos2.column
            return -1
        elseif pos1.column > pos2.column
            return 1
        else
            return 0
        end
    end
end

"""
Clear the text selection.
"""
function clear_selection(state::EditorState)::EditorState
    return EditorState(
        state.text,
        state.cursor,
        state.is_focused,
        nothing,  # Clear selection
        nothing,  # Clear selection
        state.cached_lines,
        state.text_hash,
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end

"""
Set a text selection from start to end position.
"""
function set_selection(state::EditorState, start_pos::CursorPosition, end_pos::CursorPosition)::EditorState
    return EditorState(
        state.text,
        state.cursor,
        state.is_focused,
        start_pos,
        end_pos,
        state.cached_lines,
        state.text_hash,
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end

"""
Get the currently selected text.
Returns empty string if no selection.
"""
function get_selected_text(state::EditorState)::String
    start_pos, end_pos = get_selection_range(state)

    if start_pos === nothing || end_pos === nothing
        return ""
    end

    lines = get_lines(state)

    if start_pos.line == end_pos.line
        # Selection within a single line
        if start_pos.line <= length(lines)
            line_chars = collect(lines[start_pos.line])
            start_col = clamp(start_pos.column - 1, 0, length(line_chars))
            end_col = clamp(end_pos.column - 1, 0, length(line_chars))

            if start_col < end_col
                return join(line_chars[start_col+1:end_col])
            end
        end
        return ""
    else
        # Multi-line selection
        result_parts = String[]

        for line_num in start_pos.line:end_pos.line
            if line_num <= length(lines)
                line_chars = collect(lines[line_num])

                if line_num == start_pos.line
                    # First line - from start position to end
                    start_col = clamp(start_pos.column - 1, 0, length(line_chars))
                    if start_col < length(line_chars)
                        push!(result_parts, join(line_chars[start_col+1:end]))
                    end
                elseif line_num == end_pos.line
                    # Last line - from beginning to end position
                    end_col = clamp(end_pos.column - 1, 0, length(line_chars))
                    if end_col > 0
                        push!(result_parts, join(line_chars[1:end_col]))
                    end
                else
                    # Middle line - entire line
                    push!(result_parts, lines[line_num])
                end
            end
        end

        return join(result_parts, "\n")
    end
end

"""
Delete the currently selected text and return new state.
Returns the state unchanged if no selection.
"""
function delete_selected_text(state::EditorState)::EditorState
    start_pos, end_pos = get_selection_range(state)

    if start_pos === nothing || end_pos === nothing
        return state
    end

    lines = get_lines(state)

    if start_pos.line == end_pos.line
        # Selection within a single line
        if start_pos.line <= length(lines)
            line_chars = collect(lines[start_pos.line])
            start_col = clamp(start_pos.column - 1, 0, length(line_chars))
            end_col = clamp(end_pos.column - 1, 0, length(line_chars))

            # Remove selected characters
            new_chars = [line_chars[1:start_col]; line_chars[end_col+1:end]]
            lines[start_pos.line] = join(new_chars)
        end

        new_cursor = CursorPosition(start_pos.line, start_pos.column)
    else
        # Multi-line selection
        if start_pos.line <= length(lines) && end_pos.line <= length(lines)
            # Get the parts to keep
            start_line_chars = collect(lines[start_pos.line])
            start_col = clamp(start_pos.column - 1, 0, length(start_line_chars))
            start_line_prefix = join(start_line_chars[1:start_col])

            end_line_chars = collect(lines[end_pos.line])
            end_col = clamp(end_pos.column - 1, 0, length(end_line_chars))
            end_line_suffix = join(end_line_chars[end_col+1:end])

            # Create the new combined line
            new_line = start_line_prefix * end_line_suffix

            # Remove the selected lines and replace with the combined line
            lines[start_pos.line] = new_line

            # Remove all lines between start and end (inclusive of end)
            if end_pos.line > start_pos.line
                for _ in 1:(end_pos.line-start_pos.line)
                    if start_pos.line + 1 <= length(lines)
                        deleteat!(lines, start_pos.line + 1)
                    end
                end
            end
        end

        new_cursor = CursorPosition(start_pos.line, start_pos.column)
    end

    # Create new state with updated text and cleared selection
    new_text = join(lines, "\n")
    return EditorState(
        new_text,
        new_cursor,
        state.is_focused,
        nothing,  # Clear selection
        nothing,  # Clear selection
        state.cached_lines,  # Keyed by content, so it outlives the edit
        hash(new_text),
        state.cache_id,
        state.scroll_offset_y,
        state.scroll_offset_x
    )
end

"""
Ensure the cursor is visible by adjusting scroll offsets if needed.

Arguments:
- `state`: Current editor state
- `font`: Font used for rendering text
- `size_points`: Font size in pixels
- `visible_width`: Width of the visible area in pixels (excluding padding)
- `visible_height`: Height of the visible area in pixels (excluding padding)
- `padding`: Padding around the text

Returns a new EditorState with adjusted scroll offsets if the cursor was out of view.
"""
function ensure_cursor_visible(
    state::EditorState,
    font,
    size_points::Real,
    visible_width::Float32,
    visible_height::Float32,
    padding::Float32
)::EditorState
    lines = get_lines(state)
    cursor = state.cursor

    # Calculate line height
    line_height = Float32(size_points * 1.2)

    # Calculate visible lines
    visible_lines = max(1, Int(floor(visible_height / line_height)))

    # Vertical scrolling - ensure cursor line is visible
    new_scroll_y = state.scroll_offset_y

    # If cursor is above visible area, scroll up
    if cursor.line - 1 < new_scroll_y
        new_scroll_y = cursor.line - 1
    end

    # If cursor is below visible area, scroll down
    if cursor.line - 1 >= new_scroll_y + visible_lines
        new_scroll_y = cursor.line - visible_lines
    end

    # Ensure scroll_y doesn't go negative
    new_scroll_y = max(0, new_scroll_y)

    # Horizontal scrolling - ensure cursor column is visible
    new_scroll_x = state.scroll_offset_x

    if cursor.line <= length(lines)
        line = lines[cursor.line]
        chars = collect(line)

        # Calculate cursor x position (distance from start of line)
        cursor_x = 0.0f0
        if cursor.column > 1
            text_before_cursor = join(chars[1:min(cursor.column - 1, length(chars))])
            cursor_x = measure_word_width_cached(font, text_before_cursor, size_points)
        end

        # Add some margin (e.g., half a character width) for better UX
        char_width = measure_word_width_cached(font, "W", size_points)  # Use 'W' as average char width
        margin = char_width * 0.5f0

        # If cursor is to the left of visible area, scroll left
        if cursor_x < new_scroll_x + margin
            new_scroll_x = max(0.0f0, cursor_x - margin)
        end

        # If cursor is to the right of visible area, scroll right
        if cursor_x > new_scroll_x + visible_width - margin
            new_scroll_x = cursor_x - visible_width + margin
        end

        # Ensure scroll_x doesn't go negative
        new_scroll_x = max(0.0f0, new_scroll_x)
    end

    # Only create new state if scroll offsets changed
    if new_scroll_y != state.scroll_offset_y || new_scroll_x != state.scroll_offset_x
        return EditorState(state; scroll_offset_y=new_scroll_y, scroll_offset_x=new_scroll_x)
    end

    return state
end