# Animation: values that move from one to another over a short time.
#
# A `Transition` is an immutable value kept in a component's state, like the rest of it. It says where
# the value comes from, where it is going and when it left; where it is *now* follows from the clock.
# So a frame changes no state to animate: a view reads the transition, and state changes only when
# something gets a new place to go (`retarget`).

"""
The time of the frame being drawn, `NaN` between frames. See [`frame_time`](@ref).
"""
const FRAME_TIME = Ref(NaN)

"""
    frame_time() -> Float64

The time animations are read at [s]: one value for a whole frame, so that hit testing and drawing,
and everything moving together, agree on where things are. Between frames, and without a window, it
is `time()`.
"""
frame_time()::Float64 = isnan(FRAME_TIME[]) ? time() : FRAME_TIME[]

"""Set the time [`frame_time`](@ref) answers until `end_frame_time!`."""
begin_frame_time!(now::Float64=time())::Nothing = (FRAME_TIME[] = now; nothing)
end_frame_time!()::Nothing = (FRAME_TIME[] = NaN; nothing)

"""
How a [`Transition`](@ref) spends its time: `LinearEasing` at one speed, `EaseOut` fast at first and
settling into place (an answer to a click), `EaseInOut` gently at both ends.
"""
@enum Easing LinearEasing EaseOut EaseInOut

"""The part of the way covered after the part `t` of the time, both 0 to 1."""
function ease(easing::Easing, t::Float32)::Float32
    easing == EaseOut && return 1.0f0 - (1.0f0 - t)^3
    easing == EaseInOut && return t * t * (3.0f0 - 2.0f0 * t)
    return t
end

"""
    interpolate(from, to, t)

The value the part `t` (0 to 1) of the way between two: numbers, vectors, colors, and tuples of them.
"""
interpolate(from::T, to::T, t::Float32) where {T} = from * (1.0f0 - t) + to * t  # Exact at both ends
interpolate(from::T, to::T, t::Float32) where {T<:Tuple} = map((a, b) -> interpolate(a, b, t), from, to)

"""
    Transition(value)
    Transition(from, to; duration, easing=EaseOut)

A value on its way from `from` to `to`, over `duration` seconds from now — or, with one argument, a
value at rest. Anything [`interpolate`](@ref Fugl.interpolate) takes: a number, a `Vec4f` color, a
tuple.

Keep it in the state of what it animates. Give it a new destination with [`retarget`](@ref), read it
where only the value matters (hit testing, layout) with [`transition_value`](@ref), and read it with
[`animate!`](@ref) where it is drawn, which also asks for the frames that show it moving.

```jldoctest
julia> width = Transition(100.0f0);  # At rest

julia> transition_value(width)
100.0f0

julia> width = retarget(width, 300.0f0; duration=0.2);  # On its way

julia> transition_value(width, width.start_time + 1.0)  # Long since there
300.0f0
```
"""
struct Transition{T}
    from::T
    to::T
    start_time::Float64
    duration::Float64   # [s]; 0 is at rest
    easing::Easing
end

Transition(value::T) where {T} = Transition{T}(value, value, 0.0, 0.0, LinearEasing)
Transition(from::T, to::T; duration::Real, easing::Easing=EaseOut) where {T} =
    Transition{T}(from, to, frame_time(), Float64(duration), easing)

"""
    is_animating(transition, now=frame_time()) -> Bool

Whether the value is still on its way.
"""
is_animating(transition::Transition, now::Float64=frame_time())::Bool =
    now < transition.start_time + transition.duration

"""
    transition_value(transition, now=frame_time())

Where the value is: exactly its destination once the time is up.
"""
function transition_value(transition::Transition{T}, now::Float64=frame_time())::T where {T}
    is_animating(transition, now) || return transition.to
    # Another thread may have started it just after this frame's clock was read.
    elapsed = max(now - transition.start_time, 0.0)
    return interpolate(transition.from, transition.to, ease(transition.easing, Float32(elapsed / transition.duration)))
end

"""
    retarget(transition, to; duration, easing=transition's own way of moving, EaseOut from rest)

The transition sent to `to` from wherever it is now, so one interrupted halfway turns around without
a jump. One already going there is returned as it is.
"""
function retarget(transition::Transition{T}, to::T; duration::Real,
    easing::Easing=transition.duration > 0.0 ? transition.easing : EaseOut)::Transition{T} where {T}
    transition.to == to && return transition
    return Transition(transition_value(transition), to; duration, easing)
end

"""
    animate!(transition) -> value

[`transition_value`](@ref) for the frame being drawn, asking for the next frame while the value is on
its way. Call it from `interpret_view`; at rest it asks for nothing, and the window goes idle.
"""
function animate!(transition::Transition{T})::T where {T}
    is_animating(transition) && request_redraw_after!(0)
    return transition_value(transition)
end
