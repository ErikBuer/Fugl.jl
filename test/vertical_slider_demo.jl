using Fugl
include(joinpath(@__DIR__, "..", "docs", "src", "palette.jl"))
using .DocsPalette

# A graphic equalizer: one vertical slider per band, gain in dB, centre at 0.
const BANDS = ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
const band_states = [Ref(SliderState(Float32(g), -12.0f0, 12.0f0)) for g in (4, 3, 1, 0, -2, -1, 1, 3, 5, 6)]
const master_state = Ref(SliderState(Int, 80, 0, 100))

const BAND_SLIDER = demo_slider(radius=1.5f0, track_height=14.0f0, handle_width=10.0f0)
const MASTER_SLIDER = demo_slider(radius=1.5f0, track_height=20.0f0, handle_width=14.0f0,
    handle_color=SECONDARY, fill_color=with_alpha(SECONDARY, 0.6f0), marker_color=nothing)

# A fader: the value on top, the slider taking the height between, the name underneath.
function fader(name, value_text, slider)
    IntrinsicColumn([
            IntrinsicHeight(AlignCenter(IntrinsicSize(TextLabel(value_text; style=demo_muted_text(size_points=12))))),
            slider,
            IntrinsicHeight(AlignCenter(IntrinsicSize(TextLabel(name; style=demo_text(size_points=12))))),
        ], spacing=4.0f0)
end

function equalizer()
    bands = [fader(BANDS[i], string(round(band_states[i][].value; digits=1)),
                 VerticalSlider(band_states[i][]; steps=25, style=BAND_SLIDER,
                     on_state_change=s -> band_states[i][] = s))
             for i in eachindex(BANDS)]
    master = fader("Master", "$(master_state[].value) %",
        VerticalSlider(master_state[]; style=MASTER_SLIDER,
            on_state_change=s -> master_state[] = s))

    Container(
        IntrinsicColumn([
                IntrinsicHeight(TextLabel("Equalizer (dB)"; style=demo_title())),
                Row([bands..., master], spacing=6.0f0),
            ], spacing=10.0f0),
        style=demo_page()
    )
end

if get(ENV, "FUGL_DEMO_SCREENSHOT", "") != ""
    screenshot(equalizer, ENV["FUGL_DEMO_SCREENSHOT"], 700, 360)
else
    Fugl.run(equalizer, title="Vertical Slider Demo", window_width_points=700, window_height_points=360)
end
