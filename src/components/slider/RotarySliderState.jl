"""
State of a `RotarySlider`: the value and its range, the value a double-click returns to, and the
drag in progress. A drag is anchored to the press: the value follows how far the pointer has moved
from where it went down, counted from `drag_start_value`, the value when the drag began — so it
neither jumps to the pointer nor drifts with the frame rate.
"""
struct RotarySliderState{T<:Real}
    value::T
    min_value::T
    max_value::T
    default_value::T
    is_dragging::Bool
    drag_start_value::T
    interaction_state::InteractionState
end

"""
    RotarySliderState(value, min_value, max_value; default_value=value)

A rotary slider's state at `value`, clamped to `min_value`…`max_value`. A double-click puts the
value back to `default_value`.
"""
function RotarySliderState(value::T, min_value::T, max_value::T; default_value::T=value,
    is_dragging::Bool=false, interaction_state::InteractionState=InteractionState()) where T<:Real
    clamped = clamp(value, min_value, max_value)
    return RotarySliderState{T}(clamped, min_value, max_value, clamp(default_value, min_value, max_value),
        is_dragging, clamped, interaction_state)
end

"""
    RotarySliderState(T, value, min_value, max_value; default_value=value)

The same, with every number converted to `T` (`RotarySliderState(Int, 64, 0, 127)`).
"""
function RotarySliderState(::Type{T}, value, min_value, max_value; default_value=value,
    is_dragging::Bool=false, interaction_state::InteractionState=InteractionState()) where T<:Real
    return RotarySliderState(T(value), T(min_value), T(max_value); default_value=T(default_value),
        is_dragging=is_dragging, interaction_state=interaction_state)
end

"""
A copy of `state` with the fields given changed; the value is clamped to the range.
"""
function RotarySliderState(state::RotarySliderState{T};
    value=state.value,
    min_value=state.min_value,
    max_value=state.max_value,
    default_value=state.default_value,
    is_dragging=state.is_dragging,
    drag_start_value=state.drag_start_value,
    interaction_state=state.interaction_state) where T<:Real
    return RotarySliderState{T}(clamp(T(value), T(min_value), T(max_value)), T(min_value), T(max_value),
        T(default_value), is_dragging, T(drag_start_value), interaction_state)
end

"""
Where `value` lies in the state's range, from 0 at the minimum to 1 at the maximum.
"""
function rotary_fraction(state::RotarySliderState, value::Real)::Float32
    span = Float64(state.max_value) - Float64(state.min_value)
    return span > 0 ? Float32(clamp((Float64(value) - Float64(state.min_value)) / span, 0.0, 1.0)) : 0.0f0
end
