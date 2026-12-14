"""
    ColorPickerState

The color a `ColorPicker` is editing, held as HSV + alpha rather than RGBA: the picker's
gradient field navigates saturation/value at a fixed hue, so hue has to survive positions where
RGB no longer encodes it (any grey, and every fully-dark color). Storing HSV means dragging the
value slider to black and back returns to the same hue instead of resetting to red.

`dragging` is which part the pointer currently owns — `:none`, `:field` (the
saturation/value square), `:hue`, or `:alpha` — so a drag that started on one control keeps
receiving motion even after the pointer leaves it.
"""
struct ColorPickerState
    hue::Float32          # degrees, [0, 360)
    saturation::Float32   # [0, 1]
    value::Float32        # [0, 1]
    alpha::Float32        # [0, 1]
    dragging::Symbol      # :none, :field, :hue, :alpha
end

"""
    ColorPickerState(; hue=0, saturation=1, value=1, alpha=1)

Start from an HSV triple.
"""
function ColorPickerState(;
    hue::Real=0.0f0,
    saturation::Real=1.0f0,
    value::Real=1.0f0,
    alpha::Real=1.0f0,
    dragging::Symbol=:none
)
    return ColorPickerState(
        Float32(mod(hue, 360.0)),
        clamp(Float32(saturation), 0.0f0, 1.0f0),
        clamp(Float32(value), 0.0f0, 1.0f0),
        clamp(Float32(alpha), 0.0f0, 1.0f0),
        dragging
    )
end

"""
    ColorPickerState(color::Vec4{Float32})

Start from an RGBA color. Note the caveat in `rgb_to_hsv`: a grey or black input has no
hue to recover, and comes back as hue `0`.
"""
function ColorPickerState(color::Vec4{Float32})
    h, s, v, a = hsv_from_color(color)
    return ColorPickerState(h, s, v, a, :none)
end

"""
    ColorPickerState(state; kwargs...)

Copy-constructor: rebuild with selected fields replaced.
"""
function ColorPickerState(state::ColorPickerState;
    hue=state.hue,
    saturation=state.saturation,
    value=state.value,
    alpha=state.alpha,
    dragging=state.dragging
)
    return ColorPickerState(
        Float32(mod(hue, 360.0)),
        clamp(Float32(saturation), 0.0f0, 1.0f0),
        clamp(Float32(value), 0.0f0, 1.0f0),
        clamp(Float32(alpha), 0.0f0, 1.0f0),
        dragging
    )
end

"""
    current_color(state::ColorPickerState) -> Vec4{Float32}

The RGBA color the state currently describes.
"""
current_color(state::ColorPickerState)::Vec4{Float32} =
    color_from_hsv(state.hue, state.saturation, state.value, state.alpha)

"""
    hue_color(state::ColorPickerState) -> Vec4{Float32}

The fully saturated, fully bright version of the state's hue — the color the top-right corner of
the saturation/value field and the hue slider handle show.
"""
hue_color(state::ColorPickerState)::Vec4{Float32} = color_from_hsv(state.hue, 1.0f0, 1.0f0, 1.0f0)
