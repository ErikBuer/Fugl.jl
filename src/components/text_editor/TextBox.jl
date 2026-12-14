include("text_render_cache.jl")
include("editor_state.jl")
include("editor_action.jl")
include("editor_actions.jl")
include("text_history.jl")
include("utilities.jl")
include("syntax_highlighting.jl")
include("draw.jl")
include("text_editor_style.jl")
include("completion.jl")
include("spelling.jl")

#TODO consider merging with CodeEditor.
struct TextBoxView <: AbstractTextEditorView
    state::EditorState           # Editor state containing text, cursor, etc.
    style::TextEditorStyle       # Style for the TextBox (using unified style)
    on_state_change::StateCallback{EditorState}    # Callback for all state changes (focus, text, cursor)
    on_change::FunctionWrapper{Nothing,Tuple{String}}  # Optional callback for text changes only
    on_focus::VoidCallback       # Optional callback for when component gains focus
    on_blur::VoidCallback        # Optional callback for when component loses focus
    cache_rendering::Bool        # Whether to use render caching for performance
    completion::Union{Nothing,CompletionSource}  # What the menu at the caret offers (`completion.jl`)
    completion_style::CompletionMenuStyle
    spelling::Union{Nothing,SpellChecker}  # Misspelled words underlined and corrected (`spelling.jl`)
end

function TextBox(
    state::EditorState;
    style=TextBoxStyle(),  # Use the TextBox-specific default style
    on_state_change=(new_state) -> nothing,
    on_change=(new_text) -> nothing,
    on_focus=() -> nothing,
    on_blur=() -> nothing,
    cache_rendering::Bool=true,
    completion::Union{Nothing,CompletionSource}=nothing,
    completion_style::CompletionMenuStyle=CompletionMenuStyle(),
    spelling::Union{Nothing,SpellChecker}=nothing
)::TextBoxView
    return TextBoxView(state, style,
        wrap_callback(StateCallback{EditorState}, on_state_change),
        wrap_callback(FunctionWrapper{Nothing,Tuple{String}}, on_change),
        wrap_callback(VoidCallback, on_focus),
        wrap_callback(VoidCallback, on_blur),
        cache_rendering, completion, completion_style, spelling)
end

function measure(view::TextBoxView)::Tuple{Float32,Float32}
    return (Inf32, Inf32)
end

function measure_width(view::TextBoxView, available_height::Float32)::Float32
    # TextBox width is determined by the longest line (no wrapping)
    font = get_font(view.style.text_style)
    size_points = view.style.text_style.size_points
    padding = view.style.padding

    lines = get_lines(view.state)
    max_width = 0.0f0

    for line in lines
        line_width = measure_word_width_cached(font, line, size_points)
        max_width = max(max_width, line_width)
    end

    # Add padding on both sides, plus small buffer like Text component
    return max_width + 2 * padding + 2.0f0
end

function measure_height(view::TextBoxView, available_width::Float32)::Float32
    # TextBox height is determined by the number of lines (no wrapping)
    font = get_font(view.style.text_style)
    size_points = view.style.text_style.size_points
    padding = view.style.padding
    line_height = Float32(size_points * 1.2)  # Same line spacing as in render_textbox_content

    lines = get_lines(view.state)
    total_height = length(lines) * line_height + 2 * padding

    return total_height
end

function apply_layout(view::TextBoxView, x::Float32, y::Float32, width::Float32, height::Float32)
    # The TextBox occupies the entire area provided by the parent
    return (x, y, width, height)
end

function interpret_view(view::TextBoxView, x_points::Float32, y_points::Float32, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    render_textbox(view, x_points, y_points, width_points, height_points, projection_matrix)

    # The completion menu is an overlay, so it is never in the cached texture and may hang below the box.
    source = completion_source(view.completion, view.spelling)
    if source !== nothing
        show_completion_menu!(view.state, source, view.completion_style, get_font(view.style.text_style),
            view.style.text_style.size_points, completion_placement(view, x_points, y_points, height_points),
            projection_matrix)
    end
end

"""How the box lays its lines out, for placing its completion menu."""
function completion_placement(view::TextBoxView, x::Float32, y::Float32, height::Float32)::CompletionPlacement
    size_points = view.style.text_style.size_points
    padding = view.style.padding
    return CompletionPlacement(x + padding, y + size_points + padding, Float32(size_points * 1.2), y + padding,
        y + height - padding)
end

function render_textbox(view::TextBoxView, x_points::Float32, y_points::Float32, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32})
    # Skip caching when inside clipped contexts to avoid rendering issues
    if !view.cache_rendering || vector_output(current_backend())
        render_textbox_immediate(view, x_points, y_points, width_points, height_points, projection_matrix)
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

    # Generate content hash for this text component
    content_hash = hash((view.spelling === nothing ? nothing : objectid(view.spelling), spelling_generation()),
        hash_text_content(view.state.text, view.style, view.state.is_focused, view.state.cursor, (view.state.selection_start, view.state.selection_end), view.state.scroll_offset_y, view.state.scroll_offset_x))

    # Check if we need to invalidate cache
    needs_redraw = should_invalidate_cache(cache, content_hash, bounds_pixels)

    if needs_redraw
        # Create new framebuffer if needed
        if cache.framebuffer === nothing || cache.cache_width != cache_width_pixels || cache.cache_height != cache_height_pixels
            if cache_width_pixels > 0 && cache_height_pixels > 0
                (framebuffer, color_texture, depth_texture) = create_render_framebuffer(cache_width_pixels, cache_height_pixels; with_depth=false)

                # Update cache with new framebuffer and content hash
                update_cache!(cache, framebuffer, color_texture, depth_texture, content_hash, bounds_pixels)
            else
                # Invalid size, skip rendering
                return
            end
        else
            # Update cache with existing framebuffer and new content hash
            update_cache!(cache, cache.framebuffer, cache.color_texture, cache.depth_texture, content_hash, bounds_pixels)
        end

        # Render to framebuffer
        render_textbox_to_framebuffer(view, cache, width_points, height_points, projection_matrix)
    end

    # Draw cached texture to screen
    if cache.is_valid && cache.color_texture !== nothing
        draw_cached_texture(current_backend(), cache.color_texture, x_points, y_points, width_points, height_points, projection_matrix)
    else
        # Fallback to immediate rendering if cache failed
        render_textbox_immediate(view, x_points, y_points, width_points, height_points, projection_matrix)
    end
end

function render_textbox_to_framebuffer(view::TextBoxView, cache::RenderCache, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32})
    # Push current framebuffer and viewport onto stacks
    push_framebuffer!(cache.framebuffer)
    push_viewport!(Int32(0), Int32(0), cache.cache_width, cache.cache_height)

    try
        # Clear framebuffer with transparent background
        clear_color_buffer(0.0f0, 0.0f0, 0.0f0, 0.0f0)

        # Create framebuffer-specific projection matrix in points
        fb_projection = get_orthographic_matrix(0.0f0, width_points, height_points, 0.0f0, -1.0f0, 1.0f0)

        # Render TextBox content to framebuffer
        render_textbox_content(view, 0.0f0, 0.0f0, width_points, height_points, fb_projection)
    finally
        # Always restore previous framebuffer and viewport, even if there's an exception
        pop_viewport!()
        pop_framebuffer!()
    end
end

function render_textbox_immediate(view::TextBoxView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32})
    render_textbox_content(view, x, y, width, height, projection_matrix)
end

function render_textbox_content(view::TextBoxView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32})
    # Extract style properties
    font = get_font(view.style.text_style)
    size_points = view.style.text_style.size_points
    color = view.style.text_style.color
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

    # Render each line (plain text, no syntax highlighting for TextBox)
    current_y = y + size_points + padding
    line_height = Float32(size_points * 1.2)  # Add some line spacing

    # Calculate visible line range for culling
    visible_height = height - 2 * padding
    max_visible_lines = Int(ceil(visible_height / line_height))
    start_line = scroll_y + 1
    end_line = min(length(lines), scroll_y + max_visible_lines + 1)

    for line_num in start_line:end_line
        line = lines[line_num]

        # Calculate Y position with scroll offset
        display_line_index = line_num - scroll_y
        display_y = y + size_points + padding + (display_line_index - 1) * line_height

        # Cull lines outside visible area
        if display_y < y + padding || display_y > y + height - padding
            continue
        end

        # Calculate visible width for horizontal culling
        visible_width = width - 2 * padding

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
                    x + padding - scroll_x,
                    display_y,
                    size_points,
                    projection_matrix,
                    view.style.selection_color;  # Use configurable selection color from style
                    visible_start_x=x + padding,
                    visible_end_x=x + padding + visible_width
                )
            end
        end

        # Render the line with horizontal scroll offset (same pattern as CodeEditor)
        draw_text(
            font,                # Font face
            line,                # Full line text
            x + padding - scroll_x,  # Left padding with horizontal scroll
            display_y,           # Y position
            size_points,             # Text size
            projection_matrix,   # Projection matrix
            color;               # Text color
            clip_bounds_points=Rectangle(x, y, width, height)
        )

        view.spelling === nothing || draw_misspellings(view.spelling, view.state, line_num, line, font,
            x + padding - scroll_x, display_y, size_points, view.style.misspelling_color, x + padding,
            x + padding + visible_width, projection_matrix)

        # Draw cursor if it's on this line and textbox is focused
        if view.state.is_focused && view.state.cursor.line == line_num
            draw_cursor(
                view.state.cursor,
                line,
                font,
                x + padding - scroll_x,
                display_y,
                size_points,
                projection_matrix,
                view.style.cursor_color  # Use the cursor color from style
            )
        end
        current_y += line_height
    end
end

function blur(view::TextBoxView)
    if view.state.is_focused
        new_state = EditorState(view.state; is_focused=false)
        view.on_state_change(new_state)
        view.on_blur()  # Call blur callback. Runs no matter what z-height.
    end
end

"""
Detect click events and handle focus, cursor positioning, drag selection, and double-clicks for TextBox.
"""
function detect_click(view::TextBoxView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    if view.state.is_focused
        handle_key_input(view, mouse_state, width, height)  # Handle key input if focused. Key input is unaffected by capturing.
    end

    # A press on the open completion menu takes the entry under it — before anything else, since the menu
    # may hang over whatever lies below the editor, which must not have the press.
    if mouse_state.mouse_down[LeftButton]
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
    elseif view.state.is_focused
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
            new_scroll_y = if can_scroll_vertically && mouse_state.scroll_y > 0.0
                max(0, view.state.scroll_offset_y - 1)  # Scroll up
            elseif can_scroll_vertically && mouse_state.scroll_y < 0.0
                min(max_scroll_y, view.state.scroll_offset_y + 1)  # Scroll down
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
            x, y, width, height
        )

        # Extend selection during drag
        action = ExtendMouseSelection(new_cursor_pos)
        new_state = apply_editor_action(view.state, action)

        handle_drag_outside() = view.on_state_change(new_state)
        return ClickResult(z, () -> handle_drag_outside())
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
        x, y, width, height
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

        handle_press() = begin
            view.on_state_change(new_state)
            if was_unfocused
                view.on_focus()  # Call focus callback
            end
        end
        return ClickResult(z, () -> handle_press())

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

            handle_focus_click() = begin
                view.on_state_change(new_state)
                view.on_focus()  # Call focus callback
            end
            return ClickResult(z, () -> handle_focus_click())
        else
            # Just cursor positioning - clear selection
            new_state = EditorState(view.state; cursor=new_cursor_pos, is_focused=view.state.is_focused,
                selection_start=nothing, selection_end=nothing)

            handle_click() = view.on_state_change(new_state)
            return ClickResult(z, () -> handle_click())
        end
    end

    return nothing
end

"""
Handle key input for TextBox (same as CodeEditor but without syntax highlighting).
"""
function handle_key_input(view::TextBoxView, mouse_state::InputState, width::Float32, height::Float32)

    text_changed = false
    cursor_changed = false
    selection_changed = false
    completion_changed = false
    current_state = view.state

    # Handle special key events first (arrow keys, enter, tab, etc.)
    for key_event in mouse_state.key_events
        # An open completion menu takes its keys before the text does.
        taken = completion_key(current_state, completion_source(view.completion, view.spelling), key_event)
        if taken !== nothing
            text_changed |= taken.text != current_state.text
            cursor_changed |= taken.cursor != current_state.cursor
            completion_changed = true
            current_state = taken
            continue
        end
        if Int(key_event.action) == Int(GLFW.PRESS) || Int(key_event.action) == Int(GLFW.REPEAT)
            action = key_event_to_action(key_event)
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
    for key in mouse_state.key_buffer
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

        # Calculate visible area (width and height minus padding)
        visible_width = width - 2 * padding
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