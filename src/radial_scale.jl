# ── Zooming a radial scale: the one gesture every plot with a radial axis takes ──
#
# `PolarPlot`, `SphericalPlot` and `CylindricalPlot` all draw a value as a distance from a centre,
# read between an inner and an outer limit. Moving those limits is the same gesture in all three,
# read here and nowhere else, so the three cannot drift apart:
#
# | gesture                     | moves                                                     |
# |-----------------------------|-----------------------------------------------------------|
# | Ctrl/Cmd + scroll           | the outer limit, `r_max`                                  |
# | Ctrl/Cmd + Shift + scroll   | the inner limit, `r_min` — the origin, or the z axis      |
#
# Scrolling up raises the limit. Ctrl/Cmd (`is_command_key`) is the modifier because it means the
# same on macOS and Linux; Alt/Option is taken by window managers on Linux. In a 3D plot with a
# radial axis these come before the camera's, whose zoom stays on the plain wheel and a pinch.

"""
A radial-scale gesture read from one frame's input: which limit moves, and by how much — `step`
is a fraction of the current span, positive raising the limit.
"""
struct RadialScaleGesture
    step::Float32
    inner::Bool      # true: `r_min`; false: `r_max`
end

"""
    radial_scale_gesture(input) -> Union{Nothing,RadialScaleGesture}

The radial-scale gesture this frame holds, if any (see the table above this function).

With Shift held, macOS delivers a mouse wheel as a *horizontal* scroll, so the horizontal amount is
read when there is no vertical one. The step is the zoom's own: about a tenth of the span per wheel
notch, as far as a trackpad was swiped.
"""
function radial_scale_gesture(input::InputState)::Union{Nothing,RadialScaleGesture}
    modifiers = input.modifier_keys
    is_command_key(modifiers) || return nothing
    amount = input.scroll_y
    if amount == 0.0f0 && modifiers.shift
        amount = input.scroll_x
    end
    amount == 0.0f0 && return nothing
    per_unit = input.scroll_precise ? TRACKPAD_ZOOM_PER_POINT * PRECISE_SCROLL_POINTS : WHEEL_ZOOM_PER_NOTCH
    return RadialScaleGesture(1.0f0 - exp(-per_unit * Float32(amount)), modifiers.shift)
end

"""
The smallest span a zoom may close a radial scale down to, as a fraction of what it was.

Limits that met would put everything at the centre or on the rim with nothing between. Relative
rather than absolute because the unit is the caller's: a hundredth is as meaningful in volts per
metre as in decibels.
"""
const RADIAL_MIN_SPAN_FRACTION = 0.01f0

"""
    radial_scale_zoom(r_min, r_max, step, adjust_max, adjust_min) -> (r_min, r_max)

Where a zoom leaves the limits: each one asked for moves by `step` of the current span (positive
raises it), and neither may pass the other. A proportional step is the same gesture whatever the
unit and whatever the span.
"""
function radial_scale_zoom(r_min::Float32, r_max::Float32, step::Float32,
    adjust_max::Bool, adjust_min::Bool)::Tuple{Float32,Float32}
    span = r_max - r_min
    span > 0.0f0 || (span = 1.0f0)
    delta = span * step
    minimum_span = span * RADIAL_MIN_SPAN_FRACTION
    new_max = adjust_max ? max(r_max + delta, r_min + minimum_span) : r_max
    new_min = adjust_min ? min(r_min + delta, new_max - minimum_span) : r_min
    return (new_min, new_max)
end

radial_scale_zoom(r_min::Float32, r_max::Float32, gesture::RadialScaleGesture)::Tuple{Float32,Float32} =
    radial_scale_zoom(r_min, r_max, gesture.step, !gesture.inner, gesture.inner)
