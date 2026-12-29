include("RotarySliderState.jl")
include("RotarySliderStyle.jl")

"""
    RotarySlider(state; steps, bipolar, style, dragging_style, on_state_change, on_change)

A knob, as on a synthesizer or a mixing desk: a ring open at the bottom filled up to the value, and a
pointer at it. Drag up to raise the value and down to lower it — the pointer's distance from the
press, not its angle, sets it, so the knob never jumps under the pointer; `style.drag_distance`
points cross the whole range. Scrolling over it nudges the value (by a step, or a hundredth of the
range), and a double-click puts it back to `state.default_value`.

- `state`: a `RotarySliderState`, the value, its range and the drag in progress
- `steps`: optional snapping, as `HorizontalSlider`'s (an `Int` number of steps, a step size, or `nothing`)
- `bipolar`: fill the ring from its middle rather than its minimum — a pan or a gain about zero
- `style`, `dragging_style`: a `RotarySliderStyle`, and the one used while dragging
- `on_state_change`: called with every new state (required for the knob to move)
- `on_change`: called with the value when it changes
"""
struct RotarySliderView{T<:Real} <: SizedView
    state::RotarySliderState{T}
    steps::Union{Nothing,Int,T}
    bipolar::Bool
    style::RotarySliderStyle
    dragging_style::Union{Nothing,RotarySliderStyle}
    on_state_change::StateCallback{RotarySliderState{T}}
    on_change::Callback{Nothing,Tuple{T}}
end

function RotarySlider(
    state::RotarySliderState{T};
    steps::Union{Nothing,Int,T}=nothing,
    bipolar::Bool=false,
    style::RotarySliderStyle=RotarySliderStyle(),
    dragging_style::Union{Nothing,RotarySliderStyle}=nothing,
    on_state_change::F1=(new_state) -> nothing,
    on_change::F2=(new_value) -> nothing
) where {T<:Real,F1,F2}  # `F1`, `F2`: an argument only passed on is compiled for `Function` otherwise
    return RotarySliderView{T}(state, steps, bipolar, style, dragging_style,
        wrap_callback(StateCallback{RotarySliderState{T}}, on_state_change),
        wrap_callback(Callback{Nothing,Tuple{T}}, on_change))
end

"""
The knob's centre and outer radius, centred in the area it is given and never larger than it.
"""
function rotary_geometry(view::RotarySliderView, x::Float32, y::Float32, width::Float32, height::Float32)
    radius = min(view.style.diameter, width, height) / 2
    return (x + width / 2, y + height / 2, radius)
end

"""
The angle, clockwise from straight up in radians, at which the ring shows `fraction` of the range.
"""
function rotary_angle(style::RotarySliderStyle, fraction::Float32)::Float32
    half_sweep = deg2rad(style.sweep_degrees) / 2
    return -half_sweep + fraction * 2 * half_sweep
end

"""
The point at `angle` (clockwise from up) and `radius` from (`cx`, `cy`), y down.
"""
rotary_point(cx::Float32, cy::Float32, radius::Float32, angle::Float32) =
    Point2f(cx + radius * sin(angle), cy - radius * cos(angle))

"""
The polyline of the arc from `from` to `to` (angles as `rotary_angle`'s), about one point per 4°,
appended to `points`.
"""
function rotary_arc_points!(points::Vector{Point2f}, cx::Float32, cy::Float32, radius::Float32, from::Float32, to::Float32)::Vector{Point2f}
    segments = max(2, ceil(Int, abs(to - from) / deg2rad(4.0f0)))
    for i in 0:segments
        push!(points, rotary_point(cx, cy, radius, from + (to - from) * Float32(i) / segments))
    end
    return points
end

function interpret_view(view::RotarySliderView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    style = view.state.is_dragging && view.dragging_style !== nothing ? view.dragging_style : view.style
    (cx, cy, radius) = rotary_geometry(view, x, y, width, height)
    arc_radius = radius - style.arc_width / 2

    fraction = rotary_fraction(view.state, view.state.value)
    start_angle = rotary_angle(style, 0.0f0)
    end_angle = rotary_angle(style, 1.0f0)
    value_angle = rotary_angle(style, fraction)
    origin_angle = view.bipolar ? rotary_angle(style, 0.5f0) : start_angle

    # The arcs and the pointer are drawn from pooled buffers: every backend copies a line's points
    # before `draw_line` returns.
    points = take_scratch!(POINT2F_SCRATCH)
    draw_line(rotary_arc_points!(points, cx, cy, arc_radius, start_angle, end_angle),
        style.track_color, style.arc_width, SOLID, projection_matrix)
    if abs(value_angle - origin_angle) > 1.0f-4
        empty!(points)
        draw_line(rotary_arc_points!(points, cx, cy, arc_radius, origin_angle, value_angle),
            style.fill_color, style.arc_width, SOLID, projection_matrix)
    end

    # The knob inside the ring
    body_radius = arc_radius - style.arc_width / 2 - style.gap
    if body_radius > 0 && (style.body_color[4] > 0 || style.border_width > 0)
        diameter = 2 * body_radius
        draw_rounded_rectangle(
            current_backend(),
            generate_rectangle_vertices(cx - body_radius, cy - body_radius, diameter, diameter),
            diameter, diameter,
            style.body_color, style.border_color, style.border_width,
            body_radius, projection_matrix, 1.5f0)
    end

    # The pointer: from near the centre out to the knob's edge (or to the ring, with no knob)
    pointer_outer = body_radius > 0 ? body_radius - style.border_width : arc_radius
    empty!(points)
    push!(points, rotary_point(cx, cy, 0.3f0 * pointer_outer, value_angle), rotary_point(cx, cy, pointer_outer, value_angle))
    draw_line(points, style.pointer_color, style.pointer_width, SOLID, projection_matrix)
    give_back_scratch!(POINT2F_SCRATCH, points)
end

"""
`raw` put in the state's range, converted to its number type and snapped to `steps`.
"""
function rotary_snapped_value(view::RotarySliderView{T}, raw::Float64)::T where T<:Real
    state = view.state
    clamped = clamp(raw, Float64(state.min_value), Float64(state.max_value))
    value = T <: Integer ? T(round(clamped)) : T(clamped)
    return apply_step_snapping(value, state.min_value, state.max_value, view.steps)
end

"""
How far one notch of the scroll wheel moves the value: a step, or a hundredth of the range.
"""
function rotary_scroll_increment(view::RotarySliderView)::Float64
    span = Float64(view.state.max_value) - Float64(view.state.min_value)
    steps = view.steps
    if steps isa Int
        return steps > 1 ? span / (steps - 1) : span
    elseif steps === nothing
        return rotary_default_increment(view.state.min_value, span)
    else
        return Float64(steps)
    end
end

# An integer range moves by at least one per notch.
rotary_default_increment(::Integer, span::Float64) = max(1.0, span / 100)
rotary_default_increment(::Real, span::Float64) = span / 100

function detect_click(view::RotarySliderView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    z = Int32(parent_z + 1)
    state = view.state
    (cx, cy, radius) = rotary_geometry(view, x, y, width, height)
    inside(px, py) = (px - cx)^2 + (py - cy)^2 <= radius^2

    is_mouse_inside = inside(mouse_state.x, mouse_state.y)
    new_interaction_state = update_interaction_state(
        state.interaction_state;
        is_mouse_inside=is_mouse_inside,
        is_mouse_pressed=is_mouse_inside && mouse_state.button_state[LeftButton] == IsPressed,
        current_time=time()
    )

    # Decided here as plain values; the action only applies them.
    drag_start = mouse_state.drag_start_position[LeftButton]
    dragging = mouse_state.is_dragging[LeftButton] && drag_start !== nothing &&
               (state.is_dragging || inside(drag_start[1], drag_start[2]))
    drag_ended = state.is_dragging && mouse_state.button_state[LeftButton] == IsReleased
    double_clicked = is_mouse_inside && mouse_state.was_double_clicked[LeftButton]
    scrolled = is_mouse_inside && !dragging && mouse_state.scroll_y != 0.0f0

    if dragging || (is_mouse_inside && !mouse_state.is_dragging[LeftButton])
        request_pointer!(ResizeNSPointer)
    end

    # The value the drag counts from: the state's while it lasts, the current value on its first frame
    start_value = state.is_dragging ? state.drag_start_value : state.value
    span = Float64(state.max_value) - Float64(state.min_value)
    new_value = if dragging
        travel = drag_start === nothing ? 0.0 : Float64(drag_start[2] - mouse_state.y)  # Up is positive
        rotary_snapped_value(view, Float64(start_value) + travel / view.style.drag_distance * span)
    elseif double_clicked
        state.default_value
    elseif scrolled
        rotary_snapped_value(view, Float64(state.value) + Float64(mouse_state.scroll_y) * rotary_scroll_increment(view))
    else
        state.value
    end

    value_changed = new_value != state.value
    new_is_dragging = dragging ? true : (drag_ended ? false : state.is_dragging)
    state_changed = value_changed || new_is_dragging != state.is_dragging ||
                    new_interaction_state != state.interaction_state

    state_changed || return nothing
    new_state = RotarySliderState(state; value=new_value, is_dragging=new_is_dragging,
        drag_start_value=start_value, interaction_state=new_interaction_state)
    return ClickResult(z, () -> begin
        view.on_state_change(new_state)
        if value_changed
            view.on_change(new_value)
        end
    end)
end

measure(view::RotarySliderView) = (view.style.diameter, view.style.diameter)
measure_width(view::RotarySliderView, available_height::Float32)::Float32 = view.style.diameter
measure_height(view::RotarySliderView, available_width::Float32)::Float32 = view.style.diameter
preferred_width(view::RotarySliderView)::Bool = true
preferred_height(view::RotarySliderView)::Bool = true
