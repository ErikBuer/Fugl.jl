include("DialogState.jl")
include("DialogStyle.jl")

"""
A window over the rest of the view: a frame with a title bar, a close button in its upper right
corner, and content under a line.

Unlike `Modal`, which is dragged by anywhere on it and wraps whatever it is handed, a dialog draws
its own frame, so it knows which part of it is which:

- the **title bar** — everything above the line — moves it, and a double-click on it fills the whole
  parent with the dialog, or puts it back where it was (only a `resizable` one). Dragging a dialog
  that fills its parent takes it off at the size it had before;
- the **close button** closes it, on release, and only if the press started on it;
- each **corner** resizes it, the opposite corner staying put, and each **side** resizes it along
  one axis, the opposite side staying put. It never shrinks below `min_width`
  × `min_height`, which default to the size it was given: content is laid out for that size, and a
  dialog is resized to show more of it, not to crush it.

With `show_title=false` there is no title bar, line or ✕: the content fills the frame inside its
padding, the margin around it moves the dialog, and closing is the content's business (a button of
its own, Escape). The corners and sides resize it as before.

Each of those asks for its own pointer shape while the pointer is over it, and keeps it for as long
as the drag it started lasts, wherever the pointer goes. Where it sits and how large it is live in
a `DialogState`, handed back through `on_state_change`.
"""
struct DialogView <: AbstractView
    background::AnyView
    child::AnyView
    title::String
    child_width::Float32       # The size it opens at
    child_height::Float32
    min_width::Float32
    min_height::Float32
    resizable::Bool
    show_title::Bool           # The title bar, its line and its ✕; without them the margin moves it
    state::DialogState
    style::DialogStyle
    on_state_change::StateCallback{DialogState}
    on_close::VoidCallback
    on_click_outside::VoidCallback
    capture_clicks_outside::Bool
end

function Dialog(
    background::AbstractView,
    child::AbstractView;
    title::AbstractString="",
    child_width::Real=400.0f0,
    child_height::Real=300.0f0,
    min_width::Real=child_width,
    min_height::Real=child_height,
    resizable::Bool=true,
    show_title::Bool=true,
    state::DialogState=DialogState(),
    style::DialogStyle=DialogStyle(),
    on_state_change::F1=(new_state) -> nothing,
    on_close::F2=() -> nothing,
    on_click_outside::F3=() -> nothing,
    capture_clicks_outside::Bool=true
) where {F1,F2,F3}  # `F1`, `F2`, `F3`: an argument only passed on is compiled for `Function` otherwise
    return DialogView(background, child, String(title), Float32(child_width), Float32(child_height),
        Float32(min_width), Float32(min_height), resizable, show_title, state, style,
        wrap_callback(StateCallback{DialogState}, on_state_change),
        wrap_callback(VoidCallback, on_close),
        wrap_callback(VoidCallback, on_click_outside),
        capture_clicks_outside)
end

measure(view::DialogView)::Tuple{Float32,Float32} = measure(view.background)

apply_layout(::DialogView, x::Float32, y::Float32, width::Float32, height::Float32) = (x, y, width, height)

"""
    dialog_rect(view, x, y, width, height) -> (x, y, width, height)

Where the dialog's frame is in a parent at `x, y, width, height`: at its state's size (its given
size until resized), no smaller than its minimum, and kept wholly inside the parent — or all of the
parent while it is maximized, and in between while it moves from one to the other.
"""
function dialog_rect(view::DialogView, x::Float32, y::Float32, width::Float32, height::Float32)
    restored = dialog_restored_rect(view, x, y, width, height)
    return interpolate(restored, (x, y, width, height), transition_value(view.state.expansion))
end

"""Where the dialog's frame is when it is not maximized."""
function dialog_restored_rect(view::DialogView, x::Float32, y::Float32, width::Float32, height::Float32)
    state = view.state
    (frame_width, frame_height) = dialog_restored_size(view, width, height)
    offset_x = something(state.offset_x, (width - frame_width) / 2.0f0)
    offset_y = something(state.offset_y, (height - frame_height) / 2.0f0)
    offset_x = clamp(offset_x, 0.0f0, width - frame_width)
    offset_y = clamp(offset_y, 0.0f0, height - frame_height)
    return (x + offset_x, y + offset_y, frame_width, frame_height)
end

"""The dialog's size in a parent of `width` × `height` when it is not maximized."""
dialog_restored_size(view::DialogView, width::Float32, height::Float32) = (
    clamp(something(view.state.width, view.child_width), min(view.min_width, width), width),
    clamp(something(view.state.height, view.child_height), min(view.min_height, height), height))

# The height of the title row: the title's line (as `TextLabel` measures one) or the close button,
# whichever is taller. Computed rather than measured, so it needs no font.
dialog_title_row_height(style::DialogStyle)::Float32 =
    max(Float32(style.title_style.size_points) * 1.3f0 + 2.0f0, style.close_button_size)

"""The y of the line under the title bar; everything above it is the title bar."""
dialog_separator_y(style::DialogStyle, frame_y::Float32)::Float32 =
    frame_y + style.frame.padding + dialog_title_row_height(style) + style.title_spacing

"""The rectangle the content is laid out in: under the line, inside the padding — or, with no title
bar, just inside the padding."""
function dialog_content_rect(style::DialogStyle, frame_x::Float32, frame_y::Float32, frame_width::Float32, frame_height::Float32;
    show_title::Bool=true)
    padding = style.frame.padding
    content_y = show_title ? dialog_separator_y(style, frame_y) + style.separator_width + style.title_spacing :
                frame_y + padding
    return (frame_x + padding, content_y,
        frame_width - 2 * padding, frame_y + frame_height - padding - content_y)
end

"""The close button's square, at the right end of the title row."""
function dialog_close_button_rect(style::DialogStyle, frame_x::Float32, frame_y::Float32, frame_width::Float32)
    size = style.close_button_size
    padding = style.frame.padding
    button_y = frame_y + padding + (dialog_title_row_height(style) - size) / 2.0f0
    return (frame_x + frame_width - padding - size, button_y, size, size)
end

point_in_rect(px::Float32, py::Float32, (x, y, width, height)) =
    px >= x && px <= x + width && py >= y && py <= y + height

"""
    dialog_gesture_at(view, frame, px, py) -> DialogGesture

What pressing at `(px, py)` would start. The corner grips and side bands reach a little outside the
frame, since an edge is aimed at and a press just past it would otherwise close the dialog as a
click outside. The close button wins over the top-right grip, a corner over the sides it joins, and
the top side over the title bar — the band is thin, so the rest of the bar still moves the dialog.
The side bands are thinner than the padding, so they never cover the content. A maximized dialog has
no grips or bands: its edges are the parent's, and its title bar reaches the top.
"""
function dialog_gesture_at(view::DialogView, (frame_x, frame_y, frame_width, frame_height), px::Float32, py::Float32)::DialogGesture
    style = view.style
    view.show_title && point_in_rect(px, py, dialog_close_button_rect(style, frame_x, frame_y, frame_width)) &&
        return PressCloseButton

    if view.resizable && !view.state.maximized
        grip = style.resize_grip_size
        outset = grip / 3.0f0
        near_left = frame_x - outset <= px <= frame_x + grip
        near_right = frame_x + frame_width - grip <= px <= frame_x + frame_width + outset
        near_top = frame_y - outset <= py <= frame_y + grip
        near_bottom = frame_y + frame_height - grip <= py <= frame_y + frame_height + outset
        near_top && near_left && return ResizeTopLeft
        near_top && near_right && return ResizeTopRight
        near_bottom && near_left && return ResizeBottomLeft
        near_bottom && near_right && return ResizeBottomRight

        edge = style.resize_edge_size
        within_x = frame_x - outset <= px <= frame_x + frame_width + outset
        within_y = frame_y - outset <= py <= frame_y + frame_height + outset
        within_y && frame_x - outset <= px <= frame_x + edge && return ResizeLeft
        within_y && frame_x + frame_width - edge <= px <= frame_x + frame_width + outset && return ResizeRight
        within_x && frame_y - outset <= py <= frame_y + edge && return ResizeTop
        within_x && frame_y + frame_height - edge <= py <= frame_y + frame_height + outset && return ResizeBottom
    end

    if view.show_title
        title_bar = (frame_x, frame_y, frame_width, dialog_separator_y(style, frame_y) - frame_y)
        point_in_rect(px, py, title_bar) && return MoveDialog
    elseif point_in_rect(px, py, (frame_x, frame_y, frame_width, frame_height)) &&
           !point_in_rect(px, py, dialog_content_rect(style, frame_x, frame_y, frame_width, frame_height; show_title=false))
        return MoveDialog
    end
    return NoDialogGesture
end

"""The pointer shape that says what a gesture does."""
function dialog_gesture_pointer(gesture::DialogGesture)::PointerShape
    gesture == MoveDialog && return MovePointer
    gesture == PressCloseButton && return PointingHandPointer
    gesture in (ResizeTopLeft, ResizeBottomRight) && return ResizeNWSEPointer
    gesture in (ResizeTopRight, ResizeBottomLeft) && return ResizeNESWPointer
    gesture in (ResizeLeft, ResizeRight) && return ResizeEWPointer
    gesture in (ResizeTop, ResizeBottom) && return ResizeNSPointer
    return ArrowPointer
end

# How far a maximized dialog's title bar is dragged before it comes loose, in points: as far as the
# pointer may slip between the clicks of a double-click, so that one never tears it off.
const DIALOG_RESTORE_DRAG_DISTANCE = 5.0f0

"""
Whether this frame ends a double-click that maximizes or restores the dialog, `gesture` being what
its second press started. The thin resize band along the top counts as the title bar it lies on.
"""
toggles_maximized(view::DialogView, gesture::DialogGesture, input_state::InputState)::Bool =
    view.resizable && gesture in (MoveDialog, ResizeTop) && input_state.was_double_clicked[LeftButton]

"""
A maximized dialog dragged by its title bar: once the pointer has gone far enough, back at the size it
had, under the pointer — as far along the title bar as it was — and moving from there.
"""
function dragged_maximized_state(view::DialogView, pointer_x::Float32, pointer_y::Float32,
    parent_width::Float32, parent_height::Float32)::DialogState
    state = view.state
    hypot(pointer_x - state.press_x, pointer_y - state.press_y) <= DIALOG_RESTORE_DRAG_DISTANCE && return state

    (width, height) = dialog_restored_size(view, parent_width, parent_height)
    offset_x = clamp(pointer_x - state.press_x / parent_width * width, 0.0f0, parent_width - width)
    offset_y = clamp(pointer_y - state.press_y, 0.0f0, parent_height - height)
    restored = toggle_dialog_maximized(state; duration=view.style.maximize_duration)
    return DialogState(restored; offset_x, offset_y,
        press_x=pointer_x, press_y=pointer_y, press_rect=(offset_x, offset_y, width, height))
end

"""
    dragged_dialog_state(view, pointer_x, pointer_y, parent_width, parent_height) -> DialogState

Where the move or resize in progress puts the dialog with the pointer at `(pointer_x, pointer_y)`:
its rectangle at the press, moved or stretched by the pointer's travel since then. A resize moves
only the edges being dragged — one for a side, two for a corner — the opposite ones staying where
they were, and stops at the minimum size and at the parent's edges.
"""
function dragged_dialog_state(view::DialogView, pointer_x::Float32, pointer_y::Float32,
    parent_width::Float32, parent_height::Float32)::DialogState
    state = view.state
    state.maximized && return dragged_maximized_state(view, pointer_x, pointer_y, parent_width, parent_height)
    gesture = state.gesture
    delta_x = pointer_x - state.press_x
    delta_y = pointer_y - state.press_y
    (offset_x, offset_y, width, height) = state.press_rect

    if gesture == MoveDialog
        return DialogState(state;
            offset_x=clamp(offset_x + delta_x, 0.0f0, parent_width - width),
            offset_y=clamp(offset_y + delta_y, 0.0f0, parent_height - height))
    end

    min_width = min(view.min_width, parent_width)
    min_height = min(view.min_height, parent_height)

    new_x, new_width = offset_x, width
    if resizes_left(gesture)
        right = offset_x + width
        new_x = clamp(offset_x + delta_x, 0.0f0, right - min_width)
        new_width = right - new_x
    elseif resizes_right(gesture)
        new_width = clamp(width + delta_x, min_width, parent_width - offset_x)
    end

    new_y, new_height = offset_y, height
    if resizes_top(gesture)
        bottom = offset_y + height
        new_y = clamp(offset_y + delta_y, 0.0f0, bottom - min_height)
        new_height = bottom - new_y
    elseif resizes_bottom(gesture)
        new_height = clamp(height + delta_y, min_height, parent_height - offset_y)
    end

    return DialogState(state; offset_x=new_x, offset_y=new_y, width=new_width, height=new_height)
end

function interpret_view(view::DialogView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    interpret_view(view.background, x, y, width, height, projection_matrix, cursor_position, window_size)

    animate!(view.state.expansion)  # `dialog_rect` reads it; this asks for the frames it takes.
    style = view.style
    draw_rectangle(current_backend(), generate_rectangle_vertices(x, y, width, height), style.overlay_color, projection_matrix)

    frame = dialog_rect(view, x, y, width, height)
    (frame_x, frame_y, frame_width, frame_height) = frame
    frame_style = style.frame
    draw_rounded_rectangle(
        current_backend(),
        generate_rectangle_vertices(frame_x, frame_y, frame_width, frame_height), frame_width, frame_height,
        frame_style.background_color, frame_style.border_color, frame_style.border_width,
        frame_style.corner_radius, projection_matrix, frame_style.anti_aliasing_width
    )

    if view.show_title
        draw_dialog_title_bar(view, frame, projection_matrix, cursor_position, window_size)
    end

    (content_x, content_y, content_width, content_height) = dialog_content_rect(style, frame...; show_title=view.show_title)
    interpret_view(view.child, content_x, content_y, content_width, content_height, projection_matrix, cursor_position, window_size)
end

"""The title, the line under it and the ✕."""
function draw_dialog_title_bar(view::DialogView, frame, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    style = view.style
    frame_style = style.frame
    (frame_x, frame_y, frame_width, _) = frame

    # The title, left-aligned in the title row and stopping short of the close button.
    padding = frame_style.padding
    title_row_height = dialog_title_row_height(style)
    title_width = frame_width - 2 * padding - style.close_button_size - style.title_spacing
    title_view = TextLabel(view.title; style=style.title_style, horizontal_align=:left, vertical_align=:middle, wrap_text=false)
    interpret_view(title_view, frame_x + padding, frame_y + padding, title_width, title_row_height,
        projection_matrix, cursor_position, window_size)

    # The line under the title bar, from border to border.
    separator_y = dialog_separator_y(style, frame_y)
    line_left = frame_x + frame_style.border_width
    line_right = frame_x + frame_width - frame_style.border_width
    draw_rectangle(current_backend(), RectangleCorners(
            Point2f(line_left, separator_y), Point2f(line_left, separator_y + style.separator_width),
            Point2f(line_right, separator_y + style.separator_width), Point2f(line_right, separator_y)
        ), style.separator_color, projection_matrix)

    draw_dialog_close_button(view, frame, cursor_position, projection_matrix)
end

"""The ✕, on a highlight while it is hovered or held."""
function draw_dialog_close_button(view::DialogView, frame, cursor_position::Point2f, projection_matrix::Mat4{Float32})
    style = view.style
    (frame_x, frame_y, frame_width, _) = frame
    button = dialog_close_button_rect(style, frame_x, frame_y, frame_width)
    (button_x, button_y, size, _) = button

    gesture = view.state.gesture
    hovered = gesture == PressCloseButton ||
              (gesture == NoDialogGesture && point_in_rect(cursor_position[1], cursor_position[2], button))
    if hovered
        draw_rounded_rectangle(
            current_backend(), generate_rectangle_vertices(button_x, button_y, size, size), size, size,
            style.close_hover_background, style.close_hover_background, 0.0f0,
            size / 5.0f0, projection_matrix, 1.0f0
        )
    end

    color = hovered ? style.close_hover_glyph_color : style.close_glyph_color
    inset = size * 0.3f0
    left, right = button_x + inset, button_x + size - inset
    top, bottom = button_y + inset, button_y + size - inset
    draw_line(Point2f[Point2f(left, top), Point2f(right, bottom)], color, style.close_glyph_width, SOLID, projection_matrix)
    draw_line(Point2f[Point2f(right, top), Point2f(left, bottom)], color, style.close_glyph_width, SOLID, projection_matrix)
end

function detect_click(view::DialogView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    pointer_x = Float32(input_state.x)
    pointer_y = Float32(input_state.y)
    frame = dialog_rect(view, x, y, width, height)
    state = view.state
    z = Int32(parent_z + 1000)

    # A gesture in progress owns the pointer until the button is let go, wherever the pointer goes,
    # and nothing under it sees the drag.
    if state.gesture != NoDialogGesture
        request_pointer!(dialog_gesture_pointer(state.gesture))

        if input_state.mouse_up[LeftButton] || input_state.button_state[LeftButton] != IsPressed
            toggled = toggles_maximized(view, state.gesture, input_state) ?
                      toggle_dialog_maximized(state; duration=view.style.maximize_duration) : state
            finished = DialogState(toggled; gesture=NoDialogGesture)
            close = state.gesture == PressCloseButton &&
                    dialog_gesture_at(view, frame, pointer_x, pointer_y) == PressCloseButton
            return ClickResult(z, () -> begin
                view.on_state_change(finished)
                close && view.on_close()
                return nothing
            end)
        end

        state.gesture == PressCloseButton && return ClickResult(z, () -> nothing)
        dragged = dragged_dialog_state(view, pointer_x - x, pointer_y - y, width, height)
        dragged == state && return ClickResult(z, () -> nothing)
        return ClickResult(z, () -> view.on_state_change(dragged))
    end

    zone = dialog_gesture_at(view, frame, pointer_x, pointer_y)
    if zone != NoDialogGesture && input_state.mouse_down[LeftButton]
        if toggles_maximized(view, zone, input_state)
            # A trackpad tap can go down and up within one frame: there is no gesture left to start.
            toggled = toggle_dialog_maximized(state; duration=view.style.maximize_duration)
            blur(view.background)
            return ClickResult(z, () -> view.on_state_change(toggled))
        end
        # Its own place, not where it is drawn: the two differ while it is still on its way back, and
        # the drag moves the place it is on its way to.
        (frame_x, frame_y, frame_width, frame_height) = dialog_restored_rect(view, x, y, width, height)
        pressed = DialogState(state;
            gesture=zone,
            press_x=pointer_x - x,
            press_y=pointer_y - y,
            press_rect=(frame_x - x, frame_y - y, frame_width, frame_height))
        blur(view.background)
        request_pointer!(dialog_gesture_pointer(zone))
        return ClickResult(z, () -> view.on_state_change(pressed))
    end

    content = dialog_content_rect(view.style, frame...; show_title=view.show_title)
    child_action = detect_click(view.child, input_state, content..., z)
    # After the content, so a grip or side band next to the content still shows that it resizes.
    zone != NoDialogGesture && request_pointer!(dialog_gesture_pointer(zone))
    if !isnothing(child_action)
        # Any interaction with the dialog blurs whatever was focused in the background.
        blur(view.background)
        return child_action
    end

    over_dialog = point_in_rect(pointer_x, pointer_y, frame) || zone != NoDialogGesture
    if inside_component(view, x, y, width, height, pointer_x, pointer_y) && !over_dialog
        input_state.mouse_down[LeftButton] && view.on_click_outside()

        if view.capture_clicks_outside
            blur(view.background)
            return nothing
        end
        return detect_click(view.background, input_state, x, y, width, height, Int32(parent_z + 1))
    end

    return nothing
end
