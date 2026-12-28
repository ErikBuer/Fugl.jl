"""
VerticalSlider with state management and discrete step support: `HorizontalSlider` turned upright,
the minimum at the bottom and the maximum at the top.

It takes the same `SliderState` and `SliderStyle`, the style's sizes read across the axes:
`track_height` is the track's thickness (its width here), `handle_width` the handle's length along
the track (its height here), `handle_height_offset` how much wider than the track the handle is,
and `min_width` the slider's minimum length (its height).

- `state`: SliderState containing current value, range, and interaction state
- `steps`: Optional step snapping (Int for number of steps, Real for step size, nothing for continuous)
- `style`: Style for the slider
- `on_state_change`: Callback for state changes (required for state updates)
- `on_change`: Callback for value changes only
"""
struct VerticalSliderView{T<:Real} <: SizedView
    state::SliderState{T}
    steps::Union{Nothing,Int,T}
    style::SliderStyle
    focused_style::Union{Nothing,SliderStyle}
    dragging_style::Union{Nothing,SliderStyle}
    on_state_change::StateCallback{SliderState{T}}
    on_change::Callback{Nothing,Tuple{T}}
    on_interaction_state_change::StateCallback{InteractionState}
end

function VerticalSlider(
    state::SliderState{T};
    steps::Union{Nothing,Int,T}=nothing,
    style=SliderStyle(),
    focused_style::Union{Nothing,SliderStyle}=nothing,
    dragging_style::Union{Nothing,SliderStyle}=nothing,
    on_state_change::F1=(new_state) -> nothing,
    on_change::F2=(new_value) -> nothing,
    on_interaction_state_change::F3=(new_interaction_state) -> nothing
) where {T<:Real,F1,F2,F3}  # `F1`, `F2`, `F3`: an argument only passed on is compiled for `Function` otherwise
    return VerticalSliderView{T}(state, steps, style, focused_style, dragging_style,
        wrap_callback(StateCallback{SliderState{T}}, on_state_change),
        wrap_callback(Callback{Nothing,Tuple{T}}, on_change),
        wrap_callback(StateCallback{InteractionState}, on_interaction_state_change))
end

function apply_layout(view::VerticalSliderView, x::Float32, y::Float32, width::Float32, height::Float32)
    slider_width = view.style.track_height
    handle_height = view.style.handle_width
    handle_width = slider_width + view.style.handle_height_offset

    slider_x = x + width / 2 - slider_width / 2  # Centre the track horizontally
    slider_y = y
    slider_height = height

    # The handle's top edge: at the bottom for the minimum, at the top for the maximum
    value_ratio = Float32((view.state.value - view.state.min_value) / (view.state.max_value - view.state.min_value))
    handle_y = slider_y + (1.0f0 - value_ratio) * (slider_height - handle_height)
    handle_x = slider_x - view.style.handle_height_offset / 2

    return (slider_x, slider_y, slider_width, slider_height, handle_x, handle_y, handle_width, handle_height)
end

function interpret_view(view::VerticalSliderView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    (slider_x, slider_y, slider_width, slider_height, handle_x, handle_y, handle_width, handle_height) = apply_layout(view, x, y, width, height)

    is_focused = view.state.interaction_state.is_focused
    active_style = if view.state.is_dragging && view.dragging_style !== nothing
        view.dragging_style
    elseif is_focused && view.focused_style !== nothing
        view.focused_style
    else
        view.style
    end

    # Track
    slider_vertices = generate_rectangle_vertices(slider_x, slider_y, slider_width, slider_height)
    draw_rounded_rectangle(
        current_backend(),
        slider_vertices,
        slider_width,
        slider_height,
        active_style.background_color,
        active_style.border_color,
        active_style.border_width,
        active_style.radius,
        projection_matrix,
        1.5f0
    )

    # Filled portion, from the bottom up to the value
    if view.state.value > view.state.min_value
        fill_height = Float32((view.state.value - view.state.min_value) / (view.state.max_value - view.state.min_value) * slider_height)
        fill_y = slider_y + slider_height - fill_height
        fill_vertices = generate_rectangle_vertices(slider_x, fill_y, slider_width, fill_height)
        draw_rounded_rectangle(
            current_backend(),
            fill_vertices,
            slider_width,
            fill_height,
            active_style.fill_color,
            Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.0f0),
            0.0f0,
            active_style.radius,
            projection_matrix,
            1.5f0
        )
    end

    if view.steps !== nothing && active_style.marker_color !== nothing
        draw_step_markers_as_lines(view, slider_x, slider_y, slider_width, slider_height, active_style, projection_matrix)
    end

    # Handle
    handle_vertices = generate_rectangle_vertices(handle_x, handle_y, handle_width, handle_height)
    draw_rounded_rectangle(
        current_backend(),
        handle_vertices,
        handle_width,
        handle_height,
        active_style.handle_color,
        active_style.border_color,
        active_style.border_width * 1.5f0,
        active_style.radius + 1.0f0,
        projection_matrix,
        1.5f0
    )
end

function draw_step_markers_as_lines(view::VerticalSliderView, slider_x::Float32, slider_y::Float32, slider_width::Float32, slider_height::Float32, active_style::SliderStyle, projection_matrix::Mat4{Float32})
    marker_color = active_style.marker_color
    if view.steps === nothing || marker_color === nothing
        return
    end

    num_markers = if view.steps isa Int
        view.steps
    else
        Int(round((view.state.max_value - view.state.min_value) / view.steps)) + 1
    end
    if num_markers <= 2
        return
    end

    marker_lines = Vector{SimpleLine}()
    marker_width = slider_width * 0.8f0
    marker_x_start = slider_x + (slider_width - marker_width) / 2
    marker_x_end = marker_x_start + marker_width
    handle_height = view.style.handle_width

    # Intermediate markers only, each at the handle's centre for that step
    for i in 1:(num_markers-2)
        marker_ratio = Float32(i / (num_markers - 1))
        marker_y = slider_y + (1.0f0 - marker_ratio) * (slider_height - handle_height) + handle_height / 2
        push!(marker_lines, SimpleLine([Point2f(marker_x_start, marker_y), Point2f(marker_x_end, marker_y)], marker_color, 2.0f0, SOLID))
    end

    draw_lines(current_backend(), marker_lines, projection_matrix)
end

function blur(view::VerticalSliderView)
    if view.state.interaction_state.is_focused
        view.on_interaction_state_change(blur(view.state.interaction_state))
    end
end

function detect_click(view::VerticalSliderView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    z = Int32(parent_z + 1)
    (slider_x, slider_y, slider_width, slider_height, handle_x, handle_y, handle_width, handle_height) = apply_layout(view, x, y, width, height)

    function inside_slider(px, py)
        return px >= slider_x - 5.0f0 && px <= slider_x + slider_width + 5.0f0 &&  # Slightly larger hit area
               py >= slider_y && py <= slider_y + slider_height
    end

    is_mouse_inside = inside_slider(mouse_state.x, mouse_state.y)
    is_mouse_pressed = is_mouse_inside && mouse_state.button_state[LeftButton] == IsPressed
    new_interaction_state = update_interaction_state(
        view.state.interaction_state;
        is_mouse_inside=is_mouse_inside,
        is_mouse_pressed=is_mouse_pressed,
        current_time=time()
    )

    # Decided here as plain values; the action only applies them (see HorizontalSlider).
    interaction_changed = new_interaction_state != view.state.interaction_state
    drag_ended = view.state.is_dragging && mouse_state.button_state[LeftButton] == IsReleased
    drag_start = mouse_state.drag_start_position[LeftButton]
    dragging = mouse_state.is_dragging[LeftButton] && drag_start !== nothing && inside_slider(drag_start[1], drag_start[2])
    clicked = is_mouse_inside && mouse_state.was_clicked[LeftButton]
    pointer_value = dragging || clicked ? slider_value_at(view, mouse_state.y, slider_y, slider_height) : view.state.value
    drag_moved = dragging && pointer_value != view.state.value
    drag_started = dragging && !drag_moved && !view.state.is_dragging

    if interaction_changed || drag_ended || drag_moved || drag_started
        return ClickResult(z, () -> begin
            if interaction_changed
                view.on_interaction_state_change(new_interaction_state)
                view.on_state_change(SliderState(view.state; interaction_state=new_interaction_state))
            end
            if drag_ended
                view.on_state_change(SliderState(view.state; is_dragging=false))
            end
            if drag_moved
                view.on_state_change(SliderState(view.state; value=pointer_value, is_dragging=true))
                view.on_change(pointer_value)
            elseif drag_started
                view.on_state_change(SliderState(view.state; is_dragging=true))
            end
        end)
    end

    if clicked
        return ClickResult(z, () -> begin
            view.on_state_change(SliderState(view.state; value=pointer_value))
            view.on_change(pointer_value)
        end)
    end

    return nothing
end

"""
The slider's value under the pointer at `pointer_y`, snapped to its steps; the bottom is the minimum.
"""
function slider_value_at(view::VerticalSliderView, pointer_y::Float32, slider_y::Float32, slider_height::Float32)
    relative = slider_height - clamp(pointer_y - slider_y, 0.0f0, slider_height)
    raw_value = view.state.min_value + Float32(relative) / Float32(slider_height) * (view.state.max_value - view.state.min_value)
    if typeof(view.state.min_value) <: Integer
        return apply_step_snapping(Int(round(raw_value)), view.state.min_value, view.state.max_value, view.steps)
    else
        return apply_step_snapping(raw_value, view.state.min_value, view.state.max_value, view.steps)
    end
end

vertical_slider_width(view::VerticalSliderView) = view.style.track_height + view.style.handle_height_offset + 4.0f0  # 2pt margin each side

measure(view::VerticalSliderView) = (vertical_slider_width(view), view.style.min_width)
measure_width(view::VerticalSliderView, available_height::Float32)::Float32 = vertical_slider_width(view)
measure_height(view::VerticalSliderView, available_width::Float32)::Float32 = view.style.min_width
preferred_width(view::VerticalSliderView)::Bool = true
preferred_height(view::VerticalSliderView)::Bool = false  # Expands to fill the available height
