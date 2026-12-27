"""
The look of a `RotarySlider`: a ring around a knob, the part of the ring up to the value in
`fill_color`, and a pointer line on the knob at the value.

- `diameter`: the slider's size, ring included, in points
- `arc_width`: the ring's thickness
- `sweep_degrees`: how much of a turn the ring spans, centred on the top (270 leaves the bottom open)
- `track_color`, `fill_color`: the ring behind the value, and the ring up to it
- `body_color`, `border_color`, `border_width`: the knob inside the ring (a transparent body draws none)
- `gap`: room between the ring and the knob
- `pointer_color`, `pointer_width`: the line marking the value
- `drag_distance`: how far the pointer moves, up or down, to cross the whole range
"""
struct RotarySliderStyle
    diameter::Float32
    arc_width::Float32
    sweep_degrees::Float32
    track_color::Vec4{Float32}
    fill_color::Vec4{Float32}
    body_color::Vec4{Float32}
    border_color::Vec4{Float32}
    border_width::Float32
    gap::Float32
    pointer_color::Vec4{Float32}
    pointer_width::Float32
    drag_distance::Float32
end

function RotarySliderStyle(;
    diameter=44.0f0,
    arc_width=4.0f0,
    sweep_degrees=270.0f0,
    track_color=Vec4{Float32}(0.35f0, 0.35f0, 0.35f0, 1.0f0),
    fill_color=Vec4{Float32}(1.0f0, 0.6f0, 0.2f0, 1.0f0),
    body_color=Vec4{Float32}(0.22f0, 0.22f0, 0.22f0, 1.0f0),
    border_color=Vec4{Float32}(0.45f0, 0.45f0, 0.45f0, 1.0f0),
    border_width=1.0f0,
    gap=3.0f0,
    pointer_color=Vec4{Float32}(0.9f0, 0.9f0, 0.9f0, 1.0f0),
    pointer_width=2.0f0,
    drag_distance=200.0f0
)
    return RotarySliderStyle(Float32(diameter), Float32(arc_width), Float32(sweep_degrees),
        Vec4{Float32}(track_color), Vec4{Float32}(fill_color), Vec4{Float32}(body_color),
        Vec4{Float32}(border_color), Float32(border_width), Float32(gap),
        Vec4{Float32}(pointer_color), Float32(pointer_width), Float32(drag_distance))
end

