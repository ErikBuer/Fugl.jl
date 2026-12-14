# A wheel notch scales the span by e^-0.1 (about 10 %); a trackpad by e^-1 per this many points
# swiped, so the zoom follows the fingers rather than jumping per event.
const WHEEL_ZOOM_PER_NOTCH = 0.1f0
const TRACKPAD_ZOOM_PER_POINT = 1.0f0 / 200.0f0

"""
    scroll_zoom_factor(input) -> Float32

What this frame's vertical scroll, taken as a zoom, multiplies a view's span by: below 1 zooms in
(scrolling up), above 1 out, 1 for no scroll. A wheel goes a fixed step per notch, a trackpad as far
as it was swiped (`InputState.scroll_precise`).
"""
function scroll_zoom_factor(input::InputState)::Float32
    per_unit = input.scroll_precise ? TRACKPAD_ZOOM_PER_POINT * PRECISE_SCROLL_POINTS : WHEEL_ZOOM_PER_NOTCH
    return exp(-per_unit * input.scroll_y)
end

"""
    pinch_zoom_factor(input) -> Float32

What this frame's pinch multiplies a view's span by: spreading the fingers zooms in (below 1).
"""
pinch_zoom_factor(input::InputState)::Float32 = exp(-input.magnification)

"""Whether a pinch arrived this frame."""
is_pinching(input::InputState)::Bool = input.magnification != 0.0f0
