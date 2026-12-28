include("scroll_state.jl")
include("scroll_area_style.jl")

"""
VerticalScrollArea view that wraps content and provides vertical scrolling
"""
struct VerticalScrollAreaView <: AbstractView
    content::AnyView
    scroll_state::VerticalScrollState
    style::ScrollAreaStyle
    show_scrollbar::Bool
    invert_scroll::Bool
    on_scroll_change::StateCallback{VerticalScrollState}
    on_click::Callback{Nothing,Tuple{Float32,Float32}}
end

"""
HorizontalScrollArea view that wraps content and provides horizontal scrolling
"""
struct HorizontalScrollAreaView <: AbstractView
    content::AnyView
    scroll_state::HorizontalScrollState
    style::ScrollAreaStyle
    show_scrollbar::Bool
    invert_scroll::Bool
    on_scroll_change::StateCallback{HorizontalScrollState}
    on_click::Callback{Nothing,Tuple{Float32,Float32}}
end

"""
Create a VerticalScrollArea component

# Arguments
- `content::AbstractView`: The content to be scrolled
- `scroll_state::VerticalScrollState`: Current scroll state
- `style::ScrollAreaStyle`: Styling for the scroll area
- `show_scrollbar::Bool`: Show visual scrollbar
- `invert_scroll::Bool`: Invert the sign of vertical mouse wheel scroll deltas. Matches the natural-scrolling
  convention on both macOS and Linux/Windows wheel input; set to `false` to use the raw wheel sign instead.
- `on_scroll_change::Function`: Callback when scroll state changes
- `on_click::Function`: Callback for click events
"""
function VerticalScrollArea(
    content::AbstractView;
    scroll_state::VerticalScrollState=VerticalScrollState(),
    style::ScrollAreaStyle=ScrollAreaStyle(),
    show_scrollbar::Bool=true,
    invert_scroll::Bool=true,
    on_scroll_change::F1=(new_state) -> nothing,
    on_click::F2=(x, y) -> nothing
) where {F1,F2}  # `F1`, `F2`: an argument only passed on is compiled for `Function` otherwise
    return VerticalScrollAreaView(
        content, scroll_state, style, show_scrollbar, invert_scroll,
        wrap_callback(StateCallback{VerticalScrollState}, on_scroll_change),
        wrap_callback(Callback{Nothing,Tuple{Float32,Float32}}, on_click)
    )
end

"""
Create a HorizontalScrollArea component

# Arguments
- `content::AbstractView`: The content to be scrolled
- `scroll_state::HorizontalScrollState`: Current scroll state
- `style::ScrollAreaStyle`: Styling for the scroll area
- `show_scrollbar::Bool`: Show visual scrollbar
- `invert_scroll::Bool`: Invert the sign of horizontal mouse wheel scroll deltas. Matches the natural-scrolling
  convention on both macOS and Linux/Windows wheel input; set to `false` to use the raw wheel sign instead.
- `on_scroll_change::Function`: Callback when scroll state changes
- `on_click::Function`: Callback for click events
"""
function HorizontalScrollArea(
    content::AbstractView;
    scroll_state::HorizontalScrollState=HorizontalScrollState(),
    style::ScrollAreaStyle=ScrollAreaStyle(),
    show_scrollbar::Bool=true,
    invert_scroll::Bool=true,
    on_scroll_change::F1=(new_state) -> nothing,
    on_click::F2=(x, y) -> nothing
) where {F1,F2}  # `F1`, `F2`: an argument only passed on is compiled for `Function` otherwise
    return HorizontalScrollAreaView(
        content, scroll_state, style, show_scrollbar, invert_scroll,
        wrap_callback(StateCallback{HorizontalScrollState}, on_scroll_change),
        wrap_callback(Callback{Nothing,Tuple{Float32,Float32}}, on_click)
    )
end

"""
The room the scrollbar takes beside the content, the gap included: nothing when it is not shown.
"""
reserved_scrollbar_space(view::Union{VerticalScrollAreaView,HorizontalScrollAreaView})::Float32 =
    view.show_scrollbar ? view.style.scrollbar_width + view.style.scrollbar_gap : 0.0f0

"""
Measure the vertical scroll area - takes all available space in width, measures content height
"""
function measure(view::VerticalScrollAreaView)::Tuple{Float32,Float32}
    content_width, content_height = measure(view.content)
    return (content_width, Inf32)  # Take all available height, use content width
end

"""
VerticalScrollArea height is the height of its content.
"""
function measure_height(view::VerticalScrollAreaView, available_width::Float32)::Float32
    scrollbar_space = reserved_scrollbar_space(view)
    content_width = available_width - scrollbar_space
    return measure_height(view.content, content_width)
end

function preferred_height(::VerticalScrollAreaView)::Bool
    return false  # Flexible: fills remaining space so it can scroll
end

"""
VerticalScrollArea width comes from its content (or fills if content is Inf).
"""
function measure_width(view::VerticalScrollAreaView, available_height::Float32)::Float32
    content_width, _ = measure(view.content)
    scrollbar_space = reserved_scrollbar_space(view)
    return isinf(content_width) ? Inf32 : content_width + scrollbar_space
end

"""
Measure the horizontal scroll area - measures content width, takes all available space in height
"""
function measure(view::HorizontalScrollAreaView)::Tuple{Float32,Float32}
    content_width, content_height = measure(view.content)
    return (Inf32, content_height)  # Take all available width, use content height
end

"""
HorizontalScrollArea width is the width of its content.
"""
function measure_width(view::HorizontalScrollAreaView, available_height::Float32)::Float32
    scrollbar_space = reserved_scrollbar_space(view)
    content_height = available_height - scrollbar_space
    return measure_width(view.content, content_height)
end

function preferred_width(::HorizontalScrollAreaView)::Bool
    return false  # Flexible: fills remaining space so it can scroll
end

"""
HorizontalScrollArea height comes from its content (or fills if content is Inf).
"""
function measure_height(view::HorizontalScrollAreaView, available_width::Float32)::Float32
    _, content_height = measure(view.content)
    scrollbar_space = reserved_scrollbar_space(view)
    return isinf(content_height) ? Inf32 : content_height + scrollbar_space
end

"""
Apply layout to vertical scroll area - measures content and sets up viewport
"""
function apply_layout(view::VerticalScrollAreaView, x::Float32, y::Float32, width::Float32, height::Float32)
    # Calculate available space for content (excluding scrollbar if shown)
    scrollbar_space = reserved_scrollbar_space(view)
    viewport_width = width - scrollbar_space
    viewport_height = height

    # Measure the content's full natural height given the viewport width
    content_width = viewport_width
    content_height = measure_height(view.content, viewport_width)
    if isinf(content_height)
        content_height = viewport_height
    end

    # Apply vertical scroll offset to content position
    content_x = x
    content_y = y - view.scroll_state.scroll_offset

    return (content_x, content_y, content_width, content_height, viewport_width, viewport_height)
end

"""
Apply layout to horizontal scroll area - measures content and sets up viewport
"""
function apply_layout(view::HorizontalScrollAreaView, x::Float32, y::Float32, width::Float32, height::Float32)
    # Calculate available space for content (excluding scrollbar if shown)
    scrollbar_space = reserved_scrollbar_space(view)
    viewport_width = width
    viewport_height = height - scrollbar_space

    # Measure the content's full natural width given the viewport height
    content_height = viewport_height
    content_width = measure_width(view.content, viewport_height)
    if isinf(content_width)
        content_width = viewport_width
    end

    # Apply horizontal scroll offset to content position
    content_x = x - view.scroll_state.scroll_offset
    content_y = y

    return (content_x, content_y, content_width, content_height, viewport_width, viewport_height)
end

"""
Render the vertical scroll area with content and optional scrollbar
"""
function interpret_view(view::VerticalScrollAreaView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Get layout for content and viewport
    content_x, content_y, content_width, content_height, viewport_width, viewport_height = apply_layout(view, x, y, width, height)

    # Update scroll state if measurements changed
    updated_state = if abs(content_height - view.scroll_state.content_height) > 1.0f0 ||
                       abs(viewport_height - view.scroll_state.viewport_height) > 1.0f0
        new_state = VerticalScrollState(view.scroll_state;
            content_height=content_height,
            viewport_height=viewport_height
        )
        view.on_scroll_change(new_state)
        new_state
    else
        view.scroll_state
    end

    # A vector backend clips in point space: it has no viewport, and the pixel conversion below
    # drops the origin of any enclosing transform.
    clip_content(f::F) where {F} =  # `where`: specialized on `f`, which it only passes on
        vector_output(current_backend()) ?
        with_local_clip(f, Rectangle(x, y, viewport_width, viewport_height)) :
        begin
            # Convert point-space coords to hardware pixel coords for glScissor
            total_scale = render_scale()
            window_height_px = get_current_viewport()[4]

            scissor_x = Int32(round(x * total_scale))
            scissor_y = Int32(round(window_height_px - (y + viewport_height) * total_scale))
            scissor_width = Int32(round(viewport_width * total_scale))
            scissor_height = Int32(round(viewport_height * total_scale))

            # Clip content to viewport, intersected with any enclosing scissor region
            with_scissor_clip(f, scissor_x, scissor_y, scissor_width, scissor_height)
        end

    clip_content() do
        interpret_view(view.content, content_x, content_y, content_width, content_height, projection_matrix, cursor_position, window_size)
    end

    # Render scrollbar if enabled
    if view.show_scrollbar && updated_state.max_scroll > 0.0f0
        render_vertical_scrollbar(view, x, y, width, height, updated_state, viewport_width, viewport_height, projection_matrix, cursor_position)
    end
end

"""
Render the horizontal scroll area with content and optional scrollbar
"""
function interpret_view(view::HorizontalScrollAreaView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Get layout for content and viewport
    content_x, content_y, content_width, content_height, viewport_width, viewport_height = apply_layout(view, x, y, width, height)

    # Update scroll state if measurements changed
    updated_state = if abs(content_width - view.scroll_state.content_width) > 1.0f0 ||
                       abs(viewport_width - view.scroll_state.viewport_width) > 1.0f0
        new_state = HorizontalScrollState(view.scroll_state;
            content_width=content_width,
            viewport_width=viewport_width
        )
        view.on_scroll_change(new_state)
        new_state
    else
        view.scroll_state
    end

    # A vector backend clips in point space: it has no viewport, and the pixel conversion below
    # drops the origin of any enclosing transform.
    clip_content(f::F) where {F} =  # `where`: specialized on `f`, which it only passes on
        vector_output(current_backend()) ?
        with_local_clip(f, Rectangle(x, y, viewport_width, viewport_height)) :
        begin
            # Convert point-space coords to hardware pixel coords for glScissor
            total_scale = render_scale()
            window_height_px = get_current_viewport()[4]

            scissor_x = Int32(round(x * total_scale))
            scissor_y = Int32(round(window_height_px - (y + viewport_height) * total_scale))
            scissor_width = Int32(round(viewport_width * total_scale))
            scissor_height = Int32(round(viewport_height * total_scale))

            # Clip content to viewport, intersected with any enclosing scissor region
            with_scissor_clip(f, scissor_x, scissor_y, scissor_width, scissor_height)
        end

    clip_content() do
        interpret_view(view.content, content_x, content_y, content_width, content_height, projection_matrix, cursor_position, window_size)
    end

    # Render scrollbar if enabled
    if view.show_scrollbar && updated_state.max_scroll > 0.0f0
        render_horizontal_scrollbar(view, x, y, width, height, updated_state, viewport_width, viewport_height, projection_matrix, cursor_position)
    end
end

"""
The thumb's start and length along a scrollbar track `track_length` long from `track_start`,
for a viewport showing `viewport_length` of `content_length` scrolled to `scroll_offset`.
"""
function scrollbar_thumb_span(track_start::Float32, track_length::Float32, viewport_length::Float32,
    content_length::Float32, scroll_offset::Float32, max_scroll::Float32)::Tuple{Float32,Float32}
    thumb_length = min(track_length, max(20.0f0, track_length * viewport_length / content_length))  # Minimum thumb size
    position_ratio = max_scroll > 0.0f0 ? scroll_offset / max_scroll : 0.0f0
    return (track_start + (track_length - thumb_length) * position_ratio, thumb_length)
end

"""
The scroll offset that puts the thumb's start at `thumb_start` — the inverse of `scrollbar_thumb_span`.
"""
function scroll_offset_for_thumb(thumb_start::Float32, track_start::Float32, track_length::Float32,
    thumb_length::Float32, max_scroll::Float32)::Float32
    travel = track_length - thumb_length
    travel <= 0.0f0 && return 0.0f0
    return clamp((thumb_start - track_start) / travel, 0.0f0, 1.0f0) * max_scroll
end

"""
What the scrollbar does with the left button, along one axis: `pointer` and the track are along
that axis, `on_scrollbar` is whether the pointer is over the scrollbar. A press on the thumb grabs it
where it was pressed, a press on the track grabs it by its middle there, and the content follows the
pointer until the button is released — wherever the pointer goes meanwhile. The offset is worked out
from where the pointer is, never added up frame by frame. Answers the new state (`nothing` for no
change) and whether the scrollbar holds the pointer this frame.
"""
function scrollbar_drag_update(state, mouse_state::InputState, pointer::Float32, on_scrollbar::Bool,
    track_start::Float32, track_length::Float32, viewport_length::Float32, content_length::Float32)
    dragging = !isnan(state.drag_grab)
    if dragging && mouse_state.button_state[LeftButton] != IsPressed
        return (typeof(state)(state; drag_grab=NaN32), true)
    end
    state.max_scroll > 0.0f0 || return (nothing, false)
    thumb_start, thumb_length = scrollbar_thumb_span(track_start, track_length, viewport_length,
        content_length, state.scroll_offset, state.max_scroll)
    grab = if dragging
        state.drag_grab
    elseif on_scrollbar && get(mouse_state.mouse_down, LeftButton, false)
        thumb_start <= pointer <= thumb_start + thumb_length ? pointer - thumb_start : thumb_length / 2.0f0
    else
        return (nothing, false)
    end
    offset = scroll_offset_for_thumb(pointer - grab, track_start, track_length, thumb_length, state.max_scroll)
    offset == state.scroll_offset && dragging && return (nothing, true)
    return (typeof(state)(state; scroll_offset=offset, drag_grab=grab), true)
end

"""
Render vertical scrollbar
"""
function render_vertical_scrollbar(view::VerticalScrollAreaView, x::Float32, y::Float32, width::Float32, height::Float32, state::VerticalScrollState, viewport_width::Float32, viewport_height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f)
    vscroll_x = x + viewport_width + view.style.scrollbar_gap
    vscroll_y = y
    vscroll_width = view.style.scrollbar_width
    vscroll_height = viewport_height

    # Create vertices for scrollbar background
    bg_vertices = [
        Point2f(vscroll_x, vscroll_y + vscroll_height),  # Top-left
        Point2f(vscroll_x, vscroll_y),                   # Bottom-left  
        Point2f(vscroll_x + vscroll_width, vscroll_y),   # Bottom-right
        Point2f(vscroll_x + vscroll_width, vscroll_y + vscroll_height)  # Top-right
    ]

    # Draw scrollbar background
    draw_rounded_rectangle(
        current_backend(),
        bg_vertices, vscroll_width, vscroll_height,
        view.style.scrollbar_background_color, Vec4f(0, 0, 0, 0),
        0.0f0, view.style.corner_radius, projection_matrix, 1.0f0
    )

    # Scrollbar thumb
    thumb_y, thumb_height = scrollbar_thumb_span(vscroll_y, vscroll_height, viewport_height,
        state.content_height, state.scroll_offset, state.max_scroll)
    thumb_hot = !isnan(state.drag_grab) ||
                hit_test(vscroll_x, thumb_y, vscroll_width, thumb_height, cursor_position[1], cursor_position[2])

    # Create vertices for scrollbar thumb
    thumb_vertices = [
        Point2f(vscroll_x, thumb_y + thumb_height),  # Top-left
        Point2f(vscroll_x, thumb_y),                 # Bottom-left
        Point2f(vscroll_x + vscroll_width, thumb_y), # Bottom-right
        Point2f(vscroll_x + vscroll_width, thumb_y + thumb_height)  # Top-right
    ]

    draw_rounded_rectangle(
        current_backend(),
        thumb_vertices, vscroll_width, thumb_height,
        thumb_hot ? view.style.scrollbar_hover_color : view.style.scrollbar_color, Vec4f(0, 0, 0, 0),
        0.0f0, view.style.corner_radius, projection_matrix, 1.0f0
    )
end

"""
Render horizontal scrollbar
"""
function render_horizontal_scrollbar(view::HorizontalScrollAreaView, x::Float32, y::Float32, width::Float32, height::Float32, state::HorizontalScrollState, viewport_width::Float32, viewport_height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f)
    hscroll_x = x
    hscroll_y = y + viewport_height + view.style.scrollbar_gap
    hscroll_width = viewport_width
    hscroll_height = view.style.scrollbar_width

    # Create vertices for horizontal scrollbar background
    bg_vertices = [
        Point2f(hscroll_x, hscroll_y + hscroll_height),  # Top-left
        Point2f(hscroll_x, hscroll_y),                   # Bottom-left
        Point2f(hscroll_x + hscroll_width, hscroll_y),   # Bottom-right
        Point2f(hscroll_x + hscroll_width, hscroll_y + hscroll_height)  # Top-right
    ]

    # Draw scrollbar background
    draw_rounded_rectangle(
        current_backend(),
        bg_vertices, hscroll_width, hscroll_height,
        view.style.scrollbar_background_color, Vec4f(0, 0, 0, 0),
        0.0f0, view.style.corner_radius, projection_matrix, 1.0f0
    )

    # Scrollbar thumb
    thumb_x, thumb_width = scrollbar_thumb_span(hscroll_x, hscroll_width, viewport_width,
        state.content_width, state.scroll_offset, state.max_scroll)
    thumb_hot = !isnan(state.drag_grab) ||
                hit_test(thumb_x, hscroll_y, thumb_width, hscroll_height, cursor_position[1], cursor_position[2])

    # Create vertices for horizontal scrollbar thumb
    thumb_vertices = [
        Point2f(thumb_x, hscroll_y + hscroll_height),  # Top-left
        Point2f(thumb_x, hscroll_y),                   # Bottom-left
        Point2f(thumb_x + thumb_width, hscroll_y),     # Bottom-right
        Point2f(thumb_x + thumb_width, hscroll_y + hscroll_height)  # Top-right
    ]

    draw_rounded_rectangle(
        current_backend(),
        thumb_vertices, thumb_width, hscroll_height,
        thumb_hot ? view.style.scrollbar_hover_color : view.style.scrollbar_color, Vec4f(0, 0, 0, 0),
        0.0f0, view.style.corner_radius, projection_matrix, 1.0f0
    )
end

"""
Detect clicks within the vertical scroll area
"""
function detect_click(view::VerticalScrollAreaView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    z = Int32(parent_z + 1)

    # Get mouse position relative to scroll area
    mouse_x = Float32(mouse_state.x) - x
    mouse_y = Float32(mouse_state.y) - y

    # Calculate viewport dimensions (content area excludes the scrollbar column)
    scrollbar_space = reserved_scrollbar_space(view)
    viewport_width = width - scrollbar_space
    viewport_height = height

    px = Float32(mouse_state.x)
    py = Float32(mouse_state.y)

    # The scrollbar, ahead of the content: while it holds the pointer nothing else sees it
    if view.show_scrollbar
        on_scrollbar = hit_test(x + viewport_width, y, scrollbar_space, viewport_height, px, py)
        dragged, holds_pointer = scrollbar_drag_update(view.scroll_state, mouse_state, py, on_scrollbar,
            y, viewport_height, viewport_height, view.scroll_state.content_height)
        if dragged !== nothing
            return ClickResult(z, () -> view.on_scroll_change(dragged))
        elseif holds_pointer
            return ClickResult(z, () -> nothing)
        end
    end

    # Own mouse wheel handling (clip-aware; outer scroll area takes priority over nested
    # content, preserving prior behavior). Gated on the full area incl. scrollbar column.
    if mouse_state.scroll_y != 0.0 && hit_test(x, y, width, height, px, py)
        scroll_action() = handle_vertical_scroll_wheel(view, Float32(mouse_state.scroll_y))
        return ClickResult(z, () -> scroll_action())
    end

    # Always recurse into content so focused/hovered descendants stay visited even when the
    # pointer is outside the viewport. Clip hit-testing to the viewport so content scrolled
    # out of view isn't treated as under the pointer.
    content_layout = apply_layout(view, x, y, width, height)
    content_x, content_y, content_width, content_height = content_layout[1:4]
    content_result = with_input_clip(x, y, viewport_width, viewport_height) do
        detect_click(view.content, mouse_state, content_x, content_y, content_width, content_height, z)
    end
    if content_result !== nothing
        return content_result  # Forward child's result with higher z
    end

    # Own click callback (clip-aware, gated on the viewport)
    if get(mouse_state.was_clicked, LeftButton, false) &&
       hit_test(x, y, viewport_width, viewport_height, px, py)
        content_mouse_x = mouse_x
        content_mouse_y = mouse_y + view.scroll_state.scroll_offset
        click_action() = view.on_click(content_mouse_x, content_mouse_y)
        return ClickResult(z, () -> click_action())
    end

    return nothing
end

"""
Detect clicks within the horizontal scroll area
"""
function detect_click(view::HorizontalScrollAreaView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    z = Int32(parent_z + 1)

    # Get mouse position relative to scroll area
    mouse_x = Float32(mouse_state.x) - x
    mouse_y = Float32(mouse_state.y) - y

    # Calculate viewport dimensions (content area excludes the scrollbar row)
    scrollbar_space = reserved_scrollbar_space(view)
    viewport_width = width
    viewport_height = height - scrollbar_space

    px = Float32(mouse_state.x)
    py = Float32(mouse_state.y)

    # The scrollbar, ahead of the content: while it holds the pointer nothing else sees it
    if view.show_scrollbar
        on_scrollbar = hit_test(x, y + viewport_height, viewport_width, scrollbar_space, px, py)
        dragged, holds_pointer = scrollbar_drag_update(view.scroll_state, mouse_state, px, on_scrollbar,
            x, viewport_width, viewport_width, view.scroll_state.content_width)
        if dragged !== nothing
            return ClickResult(z, () -> view.on_scroll_change(dragged))
        elseif holds_pointer
            return ClickResult(z, () -> nothing)
        end
    end

    # Own mouse wheel handling (clip-aware; outer scroll area takes priority over nested
    # content, preserving prior behavior). Gated on the full area incl. scrollbar row.
    if mouse_state.scroll_x != 0.0 && hit_test(x, y, width, height, px, py)
        scroll_action() = handle_horizontal_scroll_wheel(view, Float32(mouse_state.scroll_x))
        return ClickResult(z, () -> scroll_action())
    end

    # Always recurse into content so focused/hovered descendants stay visited even when the
    # pointer is outside the viewport. Clip hit-testing to the viewport so content scrolled
    # out of view isn't treated as under the pointer.
    content_layout = apply_layout(view, x, y, width, height)
    content_x, content_y, content_width, content_height = content_layout[1:4]
    content_result = with_input_clip(x, y, viewport_width, viewport_height) do
        detect_click(view.content, mouse_state, content_x, content_y, content_width, content_height, z)
    end
    if content_result !== nothing
        return content_result  # Forward child's result with higher z
    end

    # Own click callback (clip-aware, gated on the viewport)
    if get(mouse_state.was_clicked, LeftButton, false) &&
       hit_test(x, y, viewport_width, viewport_height, px, py)
        content_mouse_x = mouse_x + view.scroll_state.scroll_offset
        content_mouse_y = mouse_y
        click_action() = view.on_click(content_mouse_x, content_mouse_y)
        return ClickResult(z, () -> click_action())
    end

    return nothing
end

"""
Handle vertical mouse wheel scrolling
"""
function handle_vertical_scroll_wheel(view::VerticalScrollAreaView, wheel_delta_y::Float32)
    scroll_speed = 30.0f0  # Points per wheel tick
    delta = view.invert_scroll ? -wheel_delta_y : wheel_delta_y

    if view.scroll_state.max_scroll > 0.0f0
        new_offset = clamp(
            view.scroll_state.scroll_offset + delta * scroll_speed,
            0.0f0, view.scroll_state.max_scroll
        )

        # Only update if scroll position actually changed
        if new_offset != view.scroll_state.scroll_offset
            new_state = VerticalScrollState(view.scroll_state;
                scroll_offset=new_offset
            )
            view.on_scroll_change(new_state)
            return new_state
        end
    end

    return view.scroll_state
end

"""
Handle horizontal mouse wheel scrolling
"""
function handle_horizontal_scroll_wheel(view::HorizontalScrollAreaView, wheel_delta_x::Float32)
    scroll_speed = 30.0f0  # Points per wheel tick
    delta = view.invert_scroll ? -wheel_delta_x : wheel_delta_x

    if view.scroll_state.max_scroll > 0.0f0
        new_offset = clamp(
            view.scroll_state.scroll_offset + delta * scroll_speed,
            0.0f0, view.scroll_state.max_scroll
        )

        # Only update if scroll position actually changed
        if new_offset != view.scroll_state.scroll_offset
            new_state = HorizontalScrollState(view.scroll_state;
                scroll_offset=new_offset
            )
            view.on_scroll_change(new_state)
            return new_state
        end
    end

    return view.scroll_state
end

