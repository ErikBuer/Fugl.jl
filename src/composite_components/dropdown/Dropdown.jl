include("dropdown_style.jl")
include("dropdown_state.jl")

struct DropdownView <: AbstractView
    state::DropdownState
    style::DropdownStyle
    on_state_change::StateCallback{DropdownState}    # Callback for state changes
    on_select::Callback{Nothing,Tuple{String,Int}}          # Callback when an option is selected
    placeholder_text::String
end

function Dropdown(
    state::DropdownState;
    style=DropdownStyle(),
    on_state_change::F1=(new_state) -> nothing,
    on_select::F2=(selected_value, selected_index) -> nothing,
    placeholder_text="Select option..."
)::DropdownView where {F1,F2}  # `F1`, `F2`: an argument only passed on is compiled for `Function` otherwise
    return DropdownView(state, style,
        wrap_callback(StateCallback{DropdownState}, on_state_change),
        wrap_callback(Callback{Nothing,Tuple{String,Int}}, on_select),
        placeholder_text)
end

include("draw.jl")

"""
    dropdown_label(style, text) -> String

The text a dropdown draws for an option: the option itself, or its first `max_label_characters`
characters and an ellipsis when it is longer. Counted in characters rather than bytes, so a
multi-byte glyph is never cut in half.
"""
function dropdown_label(style::DropdownStyle, text::AbstractString)::String
    limit = style.max_label_characters
    (limit <= 0 || length(text) <= limit) && return String(text)
    limit == 1 && return "…"
    return string(first(text, limit - 1), "…")
end

"""
Whether `text` is drawn shortened under `style` — the case that gets a tooltip.
"""
dropdown_label_culled(style::DropdownStyle, text::AbstractString)::Bool =
    style.max_label_characters > 0 && length(text) > style.max_label_characters

"""
The extra width a dropdown button needs beyond its text: padding either side and the arrow.
"""
dropdown_chrome_width(style::DropdownStyle)::Float32 = 2 * style.padding + 20.0f0

"""
The text a list row shows: the option in full when the list is widened to fit it, otherwise the
same culled label the button shows.
"""
dropdown_list_label(style::DropdownStyle, text::AbstractString)::String =
    style.list_fits_options ? String(text) : dropdown_label(style, text)

"""
    dropdown_list_width(view, button_width) -> Float32

How wide the open list is: the button's width, or — when the style asks for it — enough for the
longest option in full, up to `list_max_width`. Used by the draw and by the hit test, which must
agree on it or a row can be seen and not clicked.
"""
function dropdown_list_width(view::DropdownView, button_width::Float32)::Float32
    view.style.list_fits_options || return button_width
    widest = 0.0f0
    for option in view.state.options
        widest = max(widest, measure_word_width_cached(view.style.text_style, option))
    end
    wanted = widest + 2 * view.style.padding
    return clamp(wanted, button_width, max(button_width, view.style.list_max_width))
end

"""
Draw `text` in full in a tooltip beside the cursor — the whole of a label the button or a row
could only show the start of. Sized to the text up to the tooltip style's width, and kept inside
the window.
"""
function draw_dropdown_tooltip(view::DropdownView, text::AbstractString, cursor_x::Float32, cursor_y::Float32,
    projection_matrix::Mat4{Float32}, window_size::Size)
    style = view.style.tooltip_style
    text = String(text)
    width = min(style.width, measure_word_width_cached(style.text_style, text) + 2 * style.padding)
    height = calculate_tooltip_text_height(text, style, width)

    # Below and to the right of the cursor, unless that runs off the window.
    offset = 14.0f0
    x = cursor_x + offset
    y = cursor_y + offset
    x + width > window_size.width && (x = max(0.0f0, cursor_x - offset - width))
    y + height > window_size.height && (y = max(0.0f0, cursor_y - offset - height))

    draw_tooltip_background(style, x, y, width, height, projection_matrix)
    draw_tooltip_text(text, style, x, y, width, height, projection_matrix, Point2f(cursor_x, cursor_y), window_size)
end

function measure(view::DropdownView)::Tuple{Float32,Float32}
    # Always return just the button height - dropdown list overlays outside bounds
    return (Inf32, control_height(view.style))
end

"""
Measure the width of the component when constrained by available height.
"""
function measure_width(view::DropdownView, available_height::Float32)::Float32
    # Wide enough for the *longest* option as it will be drawn, not for the current selection: a
    # button that changes width with what is picked in it makes the row around it jump, and every
    # option has to fit on the one line the button is.
    text_width = 0.0f0
    for option in view.state.options
        text_width = max(text_width, measure_word_width_cached(view.style.text_style, dropdown_label(view.style, option)))
    end
    isempty(view.state.options) &&
        (text_width = measure_word_width_cached(view.style.text_style, dropdown_label(view.style, view.placeholder_text)))
    return text_width + dropdown_chrome_width(view.style)
end

function preferred_height(view::DropdownView)::Bool
    return true
end

"""
Measure the height of the component when constrained by available width.
"""
function measure_height(view::DropdownView, available_width::Float32)::Float32
    # The dropdown height is just the button height - the dropdown list overlays outside bounds
    return control_height(view.style)
end

function interpret_view(view::DropdownView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Calculate button height
    button_height = control_height(view.style)

    # Draw the main dropdown button
    draw_dropdown_button(view, x, y, width, button_height, projection_matrix, cursor_position[1], cursor_position[2], window_size)

    # If open, add dropdown list to overlay system, ensuring it draws on top of other UI.
    if view.state.is_open
        dropdown_y = y + button_height
        filtered_options = get_filtered_options(view.state)
        visible_items = min(length(filtered_options), view.style.max_visible_items)
        dropdown_height = visible_items * view.style.item_height_px
        list_width = dropdown_list_width(view, width)

        # Add overlay function to render dropdown list on top
        add_overlay_function(() -> draw_dropdown_list(view, x, dropdown_y, list_width, dropdown_height, projection_matrix, window_size))

        # A hovered row whose label is still culled gets the full text beside the cursor.
        hovered = view.state.hover_index
        if hovered >= 1 && hovered <= length(view.state.options)
            hovered_option = view.state.options[hovered]
            if !view.style.list_fits_options && dropdown_label_culled(view.style, hovered_option)
                add_overlay_function(() -> draw_dropdown_tooltip(view, hovered_option, cursor_position[1], cursor_position[2], projection_matrix, window_size))
            end
        end
    elseif view.state.is_hovered
        # The button shows only the start of a long selection; resting on it shows the rest.
        selected = view.state.selected_index
        if selected >= 1 && selected <= length(view.state.options) && dropdown_label_culled(view.style, view.state.options[selected])
            selected_option = view.state.options[selected]
            add_overlay_function(() -> draw_dropdown_tooltip(view, selected_option, cursor_position[1], cursor_position[2], projection_matrix, window_size))
        end
    end
end

function detect_click(view::DropdownView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    button_height = control_height(view.style)
    mouse_x, mouse_y = input_state.x, input_state.y

    # Handle key input when dropdown is open (search functionality)
    if view.state.is_open
        handle_search_input(view, input_state)
    end

    # Check if mouse is over the dropdown button
    button_hovered = inside_component(view, x, y, width, button_height, mouse_x, mouse_y)
    list_width = dropdown_list_width(view, width)

    # TODO we can only do one state change per frame, so well need to gather up all changes
    # Update hover state for button
    if view.state.is_hovered != button_hovered
        new_state = DropdownState(view.state; is_hovered=button_hovered)
        view.on_state_change(new_state)
    end

    z = if view.state.is_open
        parent_z + 1000
    else
        parent_z
    end

    # Handle scroll wheel events when dropdown is open
    if view.state.is_open && (input_state.scroll_y != 0.0)
        dropdown_y = y + button_height
        visible_items = min(length(view.state.options), view.style.max_visible_items)
        dropdown_height = visible_items * view.style.item_height_px

        # Check if mouse is over dropdown area
        mouse_over_dropdown = (mouse_x >= x && mouse_x <= x + list_width &&
                               mouse_y >= dropdown_y && mouse_y <= dropdown_y + dropdown_height)

        if !mouse_over_dropdown
            return
        end

        # Calculate new scroll offset (discrete scrolling) based on filtered options
        filtered_options = get_filtered_options(view.state)
        max_scroll = max(0, length(filtered_options) - view.style.max_visible_items)
        new_scroll_offset = if input_state.scroll_y > 0.0
            # Scroll up (show earlier items)
            max(0, view.state.scroll_offset - 1)
        else
            # Scroll down (show later items)
            min(max_scroll, view.state.scroll_offset + 1)
        end

        if new_scroll_offset == view.state.scroll_offset
            return
        end

        if new_scroll_offset == 0 || new_scroll_offset == max_scroll
            return
        end

        new_state = DropdownState(view.state; scroll_offset=new_scroll_offset, hover_index=0)
        view.on_state_change(new_state)

        return ClickResult(z, () -> view.on_state_change(new_state))
    end

    # Handle click events
    if input_state.mouse_down[LeftButton]
        if button_hovered
            # Toggle dropdown open/closed, clear search when opening
            new_state = DropdownState(view.state; is_open=!view.state.is_open, hover_index=0, scroll_offset=0, search_text="")

            return ClickResult(z, () -> view.on_state_change(new_state))

        elseif view.state.is_open

            # Check if click is on dropdown list
            dropdown_y = y + button_height
            filtered_options = get_filtered_options(view.state)
            visible_items = min(length(filtered_options), view.style.max_visible_items)
            dropdown_height = visible_items * view.style.item_height_px

            if (mouse_x >= x && mouse_x <= x + list_width &&
                mouse_y >= dropdown_y && mouse_y <= dropdown_y + dropdown_height)

                # Calculate which item was clicked (accounting for scroll offset and filtering)
                relative_y = mouse_y - dropdown_y
                visible_item_index = Int(floor(relative_y / view.style.item_height_px)) + 1
                filtered_item_index = visible_item_index + view.state.scroll_offset
                filtered_options = get_filtered_options(view.state)

                if filtered_item_index >= 1 && filtered_item_index <= length(filtered_options)
                    # Get the actual option index from the filtered index
                    actual_item_index = get_actual_option_index(view.state, filtered_item_index)
                    # Select the item and close dropdown
                    new_state = DropdownState(view.state;
                        selected_index=actual_item_index,
                        is_open=false,
                        hover_index=0,
                        scroll_offset=0,
                        search_text="")
                    view.on_state_change(new_state)
                    on_select() = view.on_select(view.state.options[actual_item_index], actual_item_index)
                    return ClickResult(z, () -> on_select())

                end
            else
                # Click outside dropdown - close it
                new_state = DropdownState(view.state; is_open=false, hover_index=0, scroll_offset=0, search_text="")
                view.on_state_change(new_state) # Not dependent on capturing.
            end
            return
        end
    end

    # Handle hover for dropdown items (accounting for scroll offset)
    if view.state.is_open
        dropdown_y = y + button_height
        filtered_options = get_filtered_options(view.state)
        visible_items = min(length(filtered_options), view.style.max_visible_items)
        dropdown_height = visible_items * view.style.item_height_px

        if (mouse_x >= x && mouse_x <= x + list_width &&
            mouse_y >= dropdown_y && mouse_y <= dropdown_y + dropdown_height)

            relative_y = mouse_y - dropdown_y
            visible_item_index = Int(floor(relative_y / view.style.item_height_px)) + 1
            filtered_item_index = visible_item_index + view.state.scroll_offset
            filtered_options = get_filtered_options(view.state)
            actual_hover_index = get_actual_option_index(view.state, filtered_item_index)

            if actual_hover_index != view.state.hover_index && actual_hover_index >= 1 && actual_hover_index <= length(view.state.options) && filtered_item_index <= length(filtered_options)
                new_state = DropdownState(view.state; hover_index=actual_hover_index)
                return ClickResult(z, () -> view.on_state_change(new_state))
            end
        else
            # Mouse not over dropdown items
            if view.state.hover_index != 0
                new_state = DropdownState(view.state; hover_index=0)
                view.on_state_change(new_state) # Not dependent on capturing.
            end
        end
    end

    return nothing
end

"""
Handle key input for dropdown search functionality.
"""
function handle_search_input(view::DropdownView, input_state::InputState)
    if !view.state.is_open
        return  # Only handle key input when dropdown is open
    end

    current_state = view.state
    search_changed = false

    # Handle backspace key to remove characters from search text
    for key_event in input_state.key_events
        if Int(key_event.action) == Int(GLFW.PRESS) || Int(key_event.action) == Int(GLFW.REPEAT)
            if key_event.key == GLFW.KEY_BACKSPACE && !isempty(current_state.search_text)
                # Remove last character from search text
                new_search_text = current_state.search_text[1:end-1]
                current_state = DropdownState(current_state;
                    search_text=new_search_text,
                    hover_index=0,
                    scroll_offset=0)
                search_changed = true
            elseif key_event.key == GLFW.KEY_ESCAPE
                # Clear search and close dropdown on Escape
                current_state = DropdownState(current_state;
                    is_open=false,
                    search_text="",
                    hover_index=0,
                    scroll_offset=0)
                search_changed = true
            end
        end
    end

    # Handle regular character input to add to search text
    for key in input_state.key_buffer
        if key == '\b'  # Handle backspace character
            if !isempty(current_state.search_text)
                # Remove last character from search text
                new_search_text = current_state.search_text[1:end-1]
                current_state = DropdownState(current_state;
                    search_text=new_search_text,
                    hover_index=0,
                    scroll_offset=0)
                search_changed = true
            end
        elseif isprint(key)  # Handle printable characters
            new_search_text = current_state.search_text * string(key)
            current_state = DropdownState(current_state;
                search_text=new_search_text,
                hover_index=0,
                scroll_offset=0)
            search_changed = true
        end
    end

    # Update state if search text changed
    if search_changed
        view.on_state_change(current_state)
    end
end
