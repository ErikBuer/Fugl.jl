#TODO consider merging with TextBox.
struct CodeEditorView <: AbstractTextEditorView
    state::EditorState           # Editor state containing text, cursor, etc.
    style::TextEditorStyle       # Style for the CodeEditor (using unified style)
    on_state_change::StateCallback{EditorState}    # Callback for all state changes (focus, text, cursor)
    on_change::FunctionWrapper{Nothing,Tuple{String}}  # Optional callback for text changes only
    on_focus::VoidCallback       # Optional callback for when component gains focus
    on_blur::VoidCallback        # Optional callback for when component loses focus
    highlighted_lines::Vector{UnitRange{Int}}  # Lines drawn on a band of `style.line_highlight_color`
    read_only::Bool              # Selectable and copyable, never edited; no cursor is drawn
    language::Symbol             # What the text is coloured as (`code_language`)
    line_numbers::Bool           # A gutter of line numbers left of the text
    completion::Union{Nothing,CompletionSource}  # What the menu at the caret offers (`completion.jl`)
    completion_style::CompletionMenuStyle
    spelling::Union{Nothing,SpellChecker}  # Misspelled words underlined and corrected (`spelling.jl`)
end

"""
    CodeEditor(state; style, on_state_change, on_change, on_focus, on_blur, highlighted_lines,
        read_only, language, line_numbers, completion, completion_style)

`highlighted_lines` marks ranges of lines (1-based) with a full-width band behind their text — a
region of the source to draw the eye to, such as the function a caller is about to run. It is not a
selection: it has no columns, is not editable, and says nothing about the cursor.

`read_only` makes it a viewer: text can be selected with the mouse or the keyboard, select-all and
copy work, and nothing that would change the text — typing, deleting, cut, paste — does anything.
No cursor is drawn. The state still changes (selection, scroll, focus), so `on_state_change` is
still where it goes.

`language` is what the text is coloured as — `:julia`, `:c`, `:cpp`, or anything else for plain
text (see `code_language`). `line_numbers` puts a gutter of line numbers left of the text, drawn in
`style.line_number_color`, the cursor's line in `style.current_line_number_color` while focused. The
gutter stays put while the text scrolls sideways under it.

`completion` opens a menu under the word being typed, offering what that source has for it (e.g.
`LatexCompletion()`: `\\gamma` → γ); Up/Down choose, Tab takes the entry, Escape puts the menu away,
and any other key is typed as usual. Drawn in `completion_style`. None by default.

`spelling` underlines the words it says are misspelled (in `style.misspelling_color`) and offers its
corrections in the same menu while the caret is inside one. Lines inside a construct an earlier line
opened — a Markdown code fence, a block comment — are not checked. None by default.
"""
function CodeEditor(
    state::EditorState;
    style=CodeEditorStyle(),  # Use the CodeEditor-specific default style
    on_state_change=(new_state) -> nothing,
    on_change=(new_text) -> nothing,
    on_focus=() -> nothing,
    on_blur=() -> nothing,
    highlighted_lines::Vector{UnitRange{Int}}=UnitRange{Int}[],
    read_only::Bool=false,
    language::Symbol=:julia,
    line_numbers::Bool=false,
    completion::Union{Nothing,CompletionSource}=nothing,
    completion_style::CompletionMenuStyle=CompletionMenuStyle(),
    spelling::Union{Nothing,SpellChecker}=nothing
)
    return CodeEditorView(state, style,
        wrap_callback(StateCallback{EditorState}, on_state_change),
        wrap_callback(FunctionWrapper{Nothing,Tuple{String}}, on_change),
        wrap_callback(VoidCallback, on_focus),
        wrap_callback(VoidCallback, on_blur),
        highlighted_lines, read_only, language, line_numbers, completion, completion_style, spelling)
end

"""
    line_number_gutter_width(view, line_count) -> Float32

The width the line numbers take from the text's left edge: room for the widest number the text has
(two digits at least, so a short file's gutter does not widen at its tenth line), and a gap of two
digits after it. Zero without line numbers.
"""
function line_number_gutter_width(view::CodeEditorView, line_count::Int)::Float32
    view.line_numbers || return 0.0f0
    return line_number_digit_width(view) * (line_number_digits(line_count) + 2)
end

line_number_digits(line_count::Int)::Int = max(2, ndigits(line_count))
line_number_digit_width(view::CodeEditorView)::Float32 =
    Float32(measure_word_width_cached(get_font(view.style.text_style), "0", view.style.text_style.size_points))

function measure(view::CodeEditorView)::Tuple{Float32,Float32}
    # The CodeEditor fills the parent container, so it doesn't have intrinsic size
    return (0.0f0, 0.0f0)
end

"""Lines a `CodeEditor` scrolls per unit of scroll the input reports — one wheel notch."""
const SCROLL_LINES_PER_UNIT = 3

function apply_layout(view::CodeEditorView, x::Float32, y::Float32, width::Float32, height::Float32)
    # The CodeEditor occupies the entire area provided by the parent
    return (x, y, width, height)
end

function interpret_view(view::CodeEditorView, x_points::Float32, y_points::Float32, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # A vector backend has no texture to cache or blit, and content rendered into the cache's
    # framebuffer would land at that framebuffer's origin. Draw straight to the destination
    # instead (see `vector_output`).
    if vector_output(current_backend())
        render_codeeditor_content(view, x_points, y_points, width_points, height_points, projection_matrix)
        return
    end

    # Get DPI scaling to convert logical points to pixel coordinates
    scale_factor = render_scale()

    # The framebuffer is rendered in pixel coordinates to get the highest quality
    cache_width_pixels, cache_height_pixels = render_cache_pixel_size(width_points, height_points, scale_factor)

    bounds_points = (x_points, y_points, width_points, height_points)
    bounds_pixels = (Float32(x_points) * scale_factor, Float32(y_points) * scale_factor, Float32(cache_width_pixels), Float32(cache_height_pixels))

    # Get text render cache using state's cache ID
    cache = get_render_cache(view.state.cache_id)

    # Generate content hash for this code editor component
    content_hash = hash((view.highlighted_lines, view.language, view.line_numbers,
        view.style.line_number_color, view.style.current_line_number_color,
        view.spelling === nothing ? nothing : objectid(view.spelling), spelling_generation()),
        hash_text_content(view.state.text, view.style, view.state.is_focused, view.state.cursor, (view.state.selection_start, view.state.selection_end), view.state.scroll_offset_y, view.state.scroll_offset_x))

    # Check if we need to invalidate cache
    needs_redraw = should_invalidate_cache(cache, content_hash, bounds_pixels)

    if needs_redraw
        # Create new framebuffer if needed
        if cache.framebuffer === nothing || cache.cache_width != cache_width_pixels || cache.cache_height != cache_height_pixels
            if cache_width_pixels > 0 && cache_height_pixels > 0
                try
                    (framebuffer, color_texture, depth_texture) = create_render_framebuffer(cache_width_pixels, cache_height_pixels; with_depth=false)

                    # Update cache with new framebuffer and content hash
                    update_cache!(cache, framebuffer, color_texture, depth_texture, content_hash, bounds_pixels)
                catch e
                    @warn "Failed to create code editor framebuffer: $e"
                    # Fall back to immediate rendering
                    render_codeeditor_immediate(view, x_points, y_points, width_points, height_points, projection_matrix)
                    return
                end
            else
                # Invalid size, skip rendering
                return
            end
        else
            # Update cache with existing framebuffer and new content hash
            update_cache!(cache, cache.framebuffer, cache.color_texture, cache.depth_texture, content_hash, bounds_pixels)
        end

        # Render to framebuffer
        render_codeeditor_to_framebuffer(view, cache, width_points, height_points, projection_matrix)
    end

    # Draw cached texture to screen
    if cache.is_valid && cache.color_texture !== nothing
        draw_cached_texture(current_backend(), cache.color_texture, x_points, y_points, width_points, height_points, projection_matrix)
    else
        # Fallback to immediate rendering if cache failed
        render_codeeditor_immediate(view, x_points, y_points, width_points, height_points, projection_matrix)
    end

    # The completion menu is an overlay, so it is never in the cached texture and may hang below the editor.
    source = completion_source(view.completion, view.spelling)
    if source !== nothing && !view.read_only
        show_completion_menu!(view.state, source, view.completion_style, get_font(view.style.text_style),
            view.style.text_style.size_points, completion_placement(view, x_points, y_points, height_points),
            projection_matrix)
    end
end

"""How the editor lays its lines out — right of its line numbers — for placing its completion menu."""
function completion_placement(view::CodeEditorView, x::Float32, y::Float32, height::Float32)::CompletionPlacement
    size_points = view.style.text_style.size_points
    padding = view.style.padding
    return CompletionPlacement(x + padding + line_number_gutter_width(view, get_line_count(view.state)),
        y + size_points + padding, Float32(size_points * 1.2), y + padding, y + height - padding)
end

function render_codeeditor_to_framebuffer(view::CodeEditorView, cache::RenderCache, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32})
    # Push current framebuffer and viewport onto stacks
    push_framebuffer!(cache.framebuffer)
    push_viewport!(Int32(0), Int32(0), cache.cache_width, cache.cache_height)

    try
        # Clear framebuffer with transparent background
        clear_color_buffer(0.0f0, 0.0f0, 0.0f0, 0.0f0)

        # Create framebuffer-specific projection matrix in points
        fb_projection = get_orthographic_matrix(0.0f0, width_points, height_points, 0.0f0, -1.0f0, 1.0f0)

        # Render CodeEditor content with syntax highlighting to framebuffer
        render_codeeditor_content(view, 0.0f0, 0.0f0, width_points, height_points, fb_projection)
    finally
        # Always restore previous framebuffer and viewport, even if there's an exception
        pop_viewport!()
        pop_framebuffer!()
    end
end

function render_codeeditor_immediate(view::CodeEditorView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32})
    render_codeeditor_content(view, x, y, width, height, projection_matrix)
end

function render_codeeditor_content(view::CodeEditorView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32})
    # Extract style properties
    font = get_font(view.style.text_style)
    size_points = view.style.text_style.size_points
    padding = view.style.padding

    # Render the background with rounded corners
    bg_color = view.state.is_focused ?
               view.style.background_color_focused :
               view.style.background_color_unfocused

    vertex_positions = generate_rectangle_vertices(x, y, width, height)
    draw_rounded_rectangle(
        current_backend(),
        vertex_positions,
        width,
        height,
        bg_color,
        view.state.is_focused ? view.style.border_color_focused : view.style.border_color,
        view.state.is_focused ? view.style.border_width_focused : view.style.border_width,
        view.style.corner_radius,
        projection_matrix,
        1.5f0
    )

    # Split the text into lines
    lines = get_lines(view.state)

    # Apply scroll offsets
    scroll_y = view.state.scroll_offset_y
    scroll_x = view.state.scroll_offset_x

    # Render each line with syntax highlighting
    current_y = y + size_points + padding
    line_height = Float32(size_points * 1.2)  # Add some line spacing

    # Calculate visible line range for culling
    visible_height = height - 2 * padding
    max_visible_lines = Int(ceil(visible_height / line_height))
    start_line = scroll_y + 1
    end_line = min(length(lines), scroll_y + max_visible_lines + 1)

    # Every line on screen coloured from the state the lines above it leave.
    line_tokens = start_line <= end_line ? tokenized_lines(view.state, lines, start_line:end_line, view.language) : LineTokenData[]

    # The text starts right of the gutter, and is clipped there so a sideways scroll slides it
    # under the numbers rather than over them.
    gutter_width = line_number_gutter_width(view, length(lines))
    text_left = x + padding + gutter_width
    text_clip = Rectangle(text_left, y, max(0.0f0, x + width - text_left), height)
    current_line_shown = view.state.is_focused && !view.read_only

    for line_num in start_line:end_line
        line = lines[line_num]

        # Calculate Y position with scroll offset
        display_line_index = line_num - scroll_y
        display_y = y + size_points + padding + (display_line_index - 1) * line_height

        # Cull lines outside visible area
        if display_y < y + padding || display_y > y + height - padding
            continue
        end

        line_data = line_tokens[line_num-start_line+1]

        # Calculate visible width for horizontal culling
        visible_width = width - 2 * padding - gutter_width

        # The highlight band, under everything else on the line. It spans the full pitch so that
        # consecutive highlighted lines join into one block rather than a stack of stripes.
        if any(range -> line_num in range, view.highlighted_lines)
            inset = view.style.border_width
            band_top = display_y - size_points + 4 - (line_height - size_points) / 2
            band_vertices = generate_rectangle_vertices(x + inset, band_top, width - 2 * inset, line_height)
            draw_rectangle(current_backend(), band_vertices, view.style.line_highlight_color, projection_matrix)
        end

        # Draw selection background if there's a selection
        if has_selection(view.state)
            selection_start, selection_end = get_selection_range(view.state)
            if selection_start !== nothing && selection_end !== nothing
                draw_selection_background(
                    line,
                    line_num,
                    selection_start,
                    selection_end,
                    font,
                    text_left - scroll_x,
                    display_y,
                    size_points,
                    projection_matrix,
                    view.style.selection_color;  # Use configurable selection color from style
                    visible_start_x=text_left,
                    visible_end_x=text_left + visible_width
                )
            end
        end

        if view.line_numbers
            number = string(line_num)
            number_color = current_line_shown && view.state.cursor.line == line_num ?
                           view.style.current_line_number_color : view.style.line_number_color
            # Right-aligned at the widest number's end; the gutter's last two digits are the gap.
            number_right = x + padding + line_number_digit_width(view) * line_number_digits(length(lines))
            draw_text(font, number, number_right - measure_word_width_cached(font, number, size_points),
                display_y, size_points, projection_matrix, number_color;
                clip_bounds_points=Rectangle(x, y, width, height))
        end

        # Render the line using cached tokenization with horizontal scroll offset and culling
        render_line_from_cache(
            line_data,
            font,
            text_left - scroll_x,  # Left padding with horizontal scroll
            display_y,
            size_points,
            projection_matrix;
            visible_width=visible_width,
            start_x=text_left,
            clip_bounds_points=text_clip
        )

        if view.spelling !== nothing && line_data.entry_state === :code
            draw_misspellings(view.spelling, view.state, line_num, line, font, text_left - scroll_x, display_y,
                size_points, view.style.misspelling_color, text_left, text_left + visible_width, projection_matrix)
        end

        # Draw cursor if it's on this line and editor is focused
        if view.state.is_focused && !view.read_only && view.state.cursor.line == line_num
            draw_cursor(
                view.state.cursor,
                line,
                font,
                text_left - scroll_x,
                display_y,
                size_points,
                projection_matrix,
                view.style.cursor_color  # Use the cursor color from style
            )
        end
    end
end

function blur(view::CodeEditorView)
    if view.state.is_focused
        new_state = EditorState(view.state; is_focused=false)
        view.on_state_change(new_state)
        view.on_blur()  # Call blur callback. Runs no matter what z-height.
    end
end

"""
Detect click events and handle focus, cursor positioning, drag selection, and double-clicks.
"""
function detect_click(view::CodeEditorView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    if view.state.is_focused
        handle_key_input(view, mouse_state, width, height)  # Handle key input if focused. Key input is uaffected by capturing.
    end

    # A press on the open completion menu takes the entry under it — before anything else, since the menu
    # may hang over whatever lies below the editor, which must not have the press.
    if mouse_state.mouse_down[LeftButton] && !view.read_only
        pressed = completion_menu_press(view.state, completion_source(view.completion, view.spelling),
            view.completion_style, get_font(view.style.text_style), view.style.text_style.size_points,
            completion_placement(view, x, y, height), Point2f(mouse_state.x, mouse_state.y))
        if pressed !== nothing
            take_pressed_entry() = begin
                view.on_state_change(pressed)
                pressed.text == view.state.text || view.on_change(pressed.text)
            end
            return ClickResult(Int32(parent_z + 1000), () -> take_pressed_entry())
        end
    elseif view.state.is_focused && !view.read_only
        # The pointer moving over the menu chooses the entry under it, as a dropdown's list does.
        hovered = completion_menu_hover(view.state, completion_source(view.completion, view.spelling),
            view.completion_style, get_font(view.style.text_style), view.style.text_style.size_points,
            completion_placement(view, x, y, height), Point2f(mouse_state.x, mouse_state.y))
        hovered === nothing || return ClickResult(Int32(parent_z + 1000), () -> view.on_state_change(hovered))
    end

    # Check if mouse is inside component
    mouse_inside = inside_component(view, x, y, width, height, mouse_state.x, mouse_state.y)

    # Handle scroll wheel events when mouse is over component
    if mouse_inside && (mouse_state.scroll_y != 0.0 || mouse_state.scroll_x != 0.0)
        lines = get_lines(view.state)
        padding = view.style.padding
        size_points = view.style.text_style.size_points
        line_height = Float32(size_points * 1.2)
        visible_height = height - 2 * padding
        visible_width = width - 2 * padding
        max_visible_lines = Int(ceil(visible_height / line_height))
        max_scroll_y = max(0, length(lines) - max_visible_lines)

        # Check if Shift key is pressed - if so, convert vertical scroll to horizontal
        shift_pressed = mouse_state.modifier_keys.shift

        # Only allow scrolling if content extends beyond visible area
        can_scroll_vertically = max_scroll_y > 0

        if shift_pressed && mouse_state.scroll_y != 0.0
            # Shift + scroll: use vertical scroll for horizontal scrolling
            horizontal_scroll_amount = 20.0f0  # Pixels per scroll notch
            new_scroll_x = if mouse_state.scroll_y > 0.0
                max(0.0f0, view.state.scroll_offset_x - horizontal_scroll_amount)  # Scroll left
            else
                view.state.scroll_offset_x + horizontal_scroll_amount  # Scroll right
            end
            new_scroll_y = view.state.scroll_offset_y  # Don't change vertical scroll
        else
            # Normal scroll: vertical scrolling (only if content exceeds visible area)
            lines_scrolled = max(1, round(Int, abs(mouse_state.scroll_y) * SCROLL_LINES_PER_UNIT))
            new_scroll_y = if can_scroll_vertically && mouse_state.scroll_y > 0.0
                max(0, view.state.scroll_offset_y - lines_scrolled)  # Scroll up
            elseif can_scroll_vertically && mouse_state.scroll_y < 0.0
                min(max_scroll_y, view.state.scroll_offset_y + lines_scrolled)  # Scroll down
            else
                view.state.scroll_offset_y
            end

            # Also handle native horizontal scroll from trackpad
            horizontal_scroll_amount = 20.0f0  # Pixels per scroll notch
            new_scroll_x = if mouse_state.scroll_x > 0.0
                max(0.0f0, view.state.scroll_offset_x - horizontal_scroll_amount)  # Scroll left
            elseif mouse_state.scroll_x < 0.0
                view.state.scroll_offset_x + horizontal_scroll_amount  # Scroll right
            else
                view.state.scroll_offset_x
            end
        end

        if new_scroll_y != view.state.scroll_offset_y || new_scroll_x != view.state.scroll_offset_x
            z = Int32(parent_z + 1)
            scroll_action() = begin
                new_state = EditorState(view.state; scroll_offset_y=new_scroll_y, scroll_offset_x=new_scroll_x)
                view.on_state_change(new_state)
            end
            return ClickResult(z, () -> scroll_action())
        end
    end

    # Check if we're currently dragging from inside the component (like HorizontalSlider)
    is_dragging_from_inside = mouse_state.is_dragging[LeftButton] &&
        mouse_state.drag_start_position[LeftButton] !== nothing &&
        inside_component(view, x, y, width, height,
            mouse_state.drag_start_position[LeftButton]...)

    # Handle selection dragging even when mouse is outside component
    if is_dragging_from_inside && !mouse_inside
        z = Int32(parent_z + 1)

        # Calculate cursor position from mouse coordinates (allow outside bounds)
        text_font = get_font(view.style.text_style)
        new_cursor_pos = mouse_to_cursor_position(
            view.state,
            text_font,
            view.style.text_style.size_points,
            view.style.padding,
            mouse_state.x,
            mouse_state.y,
            x, y, width, height;
            text_inset_x=line_number_gutter_width(view, get_line_count(view.state))
        )

        # Extend selection during drag
        action = ExtendMouseSelection(new_cursor_pos)
        new_state = apply_editor_action(view.state, action)

        handle_drag_outside_editor() = view.on_state_change(new_state)
        return ClickResult(z, () -> handle_drag_outside_editor())
    end

    if !mouse_inside
        # Mouse clicked outside component
        if view.state.is_focused && (mouse_state.mouse_down[LeftButton])
            blur(view)
        end
        return nothing # Independent of click capturing
    end

    z = Int32(parent_z + 1)

    # Calculate cursor position from mouse coordinates
    text_font = get_font(view.style.text_style)
    new_cursor_pos = mouse_to_cursor_position(
        view.state,
        text_font,
        view.style.text_style.size_points,
        view.style.padding,
        mouse_state.x,
        mouse_state.y,
        x, y, width, height;
        text_inset_x=line_number_gutter_width(view, get_line_count(view.state))
    )

    # Handle different mouse events
    if mouse_state.was_double_clicked[LeftButton]
        # Double-click: select word
        action = SelectWord(new_cursor_pos)
        new_state = apply_editor_action(view.state, action)
        was_unfocused = !view.state.is_focused
        new_state = EditorState(new_state; is_focused=true)

        handle_double_click() = begin
            view.on_state_change(new_state)
            if was_unfocused
                view.on_focus()  # Call focus callback if component gained focus
            end
        end
        return ClickResult(z, () -> handle_double_click())

    elseif mouse_state.button_state[LeftButton] == IsPressed &&
        mouse_state.is_dragging[LeftButton] &&
        mouse_state.drag_start_position[LeftButton] !== nothing &&
        inside_component(view, x, y, width, height, mouse_state.drag_start_position[LeftButton]...)
        # Mouse drag: extend selection (only if drag started inside)
        action = ExtendMouseSelection(new_cursor_pos)
        new_state = apply_editor_action(view.state, action)

        handle_drag_inside() = view.on_state_change(new_state)
        return ClickResult(z, () -> handle_drag_inside())

    elseif mouse_state.mouse_down[LeftButton] && mouse_state.drag_start_position[LeftButton] !== nothing && !mouse_state.is_dragging[LeftButton]
        # Mouse press (start of potential drag): start selection
        action = StartMouseSelection(new_cursor_pos)
        new_state = apply_editor_action(view.state, action)

        # Also handle focus if needed
        was_unfocused = !view.state.is_focused
        if !view.state.is_focused
            new_state = EditorState(new_state; is_focused=true)
        end

        handle_click_or_drag() = begin
            view.on_state_change(new_state)
            if was_unfocused
                view.on_focus()  # Call focus callback
            end
        end
        return ClickResult(z, () -> handle_click_or_drag())

    elseif mouse_state.button_state[LeftButton] == IsReleased && has_selection(view.state)
        # Mouse released after dragging with selection: keep selection and don't move cursor
        # No state change needed - selection and cursor position are already correct from the drag operation
        return nothing

    elseif mouse_state.mouse_down[LeftButton]
        # Simple click: move cursor and clear selection
        if !view.state.is_focused
            # Focus change and cursor positioning
            new_state = EditorState(view.state; cursor=new_cursor_pos, is_focused=true,
                selection_start=nothing, selection_end=nothing)
            handle_focus_and_click() = begin
                view.on_state_change(new_state)
                view.on_focus()  # Call focus callback
            end
            return ClickResult(z, () -> handle_focus_and_click())

        else
            # Just cursor positioning - clear selection
            new_state = EditorState(view.state; cursor=new_cursor_pos, is_focused=view.state.is_focused,
                selection_start=nothing, selection_end=nothing)
            return ClickResult(z, () -> view.on_state_change(new_state))
        end
    end

    return nothing
end

function handle_key_input(view::CodeEditorView, mouse_state::InputState, width::Float32, height::Float32)
    if !view.state.is_focused
        return  # Only handle key input when the CodeEditor is focused
    end

    text_changed = false
    cursor_changed = false
    selection_changed = false
    completion_changed = false
    current_state = view.state

    # Handle special key events first (arrow keys, enter, tab, etc.)
    for key_event in mouse_state.key_events
        # An open completion menu takes its keys before the text does.
        taken = view.read_only ? nothing : completion_key(current_state, completion_source(view.completion, view.spelling), key_event)
        if taken !== nothing
            text_changed |= taken.text != current_state.text
            cursor_changed |= taken.cursor != current_state.cursor
            completion_changed = true
            current_state = taken
            continue
        end
        if Int(key_event.action) == Int(GLFW.PRESS) || Int(key_event.action) == Int(GLFW.REPEAT)
            action = key_event_to_action(key_event)
            # A viewer selects and copies; anything that would change the text is dropped.
            if view.read_only && (action isa InsertText || action isa DeleteText || action isa Undo || action isa Redo ||
                (action isa ClipboardAction && action.action !== :copy))
                action = nothing
            end
            if action !== nothing
                old_cursor = current_state.cursor
                old_text = current_state.text
                old_selection_start = current_state.selection_start
                old_selection_end = current_state.selection_end
                current_state = apply_editor_action(current_state, action)

                # Check if text changed — an undo, a redo, a cut or a paste changes it too
                if action isa InsertText || action isa DeleteText || current_state.text != old_text
                    text_changed = true
                end

                # Check if cursor changed (for any action including MoveCursor)
                if current_state.cursor != old_cursor
                    cursor_changed = true
                end

                # Check if selection changed
                if current_state.selection_start != old_selection_start || current_state.selection_end != old_selection_end
                    selection_changed = true
                end
            end
        end
    end

    # Handle regular character input (but skip special characters that are handled above)
    for key in (view.read_only ? Char[] : mouse_state.key_buffer)
        # Skip special characters that are handled by key events
        if key != '\n' && key != '\t' && key != '\b'  # Skip newline, tab, and backspace
            old_text = current_state.text
            action = InsertText(string(key))
            current_state = apply_editor_action(current_state, action)
            text_changed = true
            cursor_changed = true  # Text insertion also moves cursor
        end
    end

    # Trigger callbacks if text, cursor, selection or the completion menu changed
    if text_changed || cursor_changed || selection_changed || completion_changed
        # Ensure cursor is visible by adjusting scroll offsets if needed
        font = get_font(view.style.text_style)
        size_points = view.style.text_style.size_points
        padding = view.style.padding

        # Calculate visible area (width and height minus padding, and the gutter)
        visible_width = width - 2 * padding - line_number_gutter_width(view, get_line_count(current_state))
        visible_height = height - 2 * padding

        current_state = ensure_cursor_visible(
            current_state,
            font,
            size_points,
            visible_width,
            visible_height,
            padding
        )

        # Always call the state change callback
        view.on_state_change(current_state)

        # Additionally call the text change callback if text actually changed
        if text_changed
            view.on_change(current_state.text)
        end
    end
end