using Fugl
include(joinpath(@__DIR__, "..", "docs", "src", "palette.jl"))
using .DocsPalette

# A synthesizer's device panel, the knobs in groups. Drag a knob up or down, scroll over it, or
# double-click it to return it to its default.
const cutoff = Ref(RotarySliderState(0.6f0, 0.0f0, 1.0f0))          # Mapped to 20 Hz … 20 kHz
const resonance = Ref(RotarySliderState(Int, 30, 0, 100; default_value=0))
const drive = Ref(RotarySliderState(4.0f0, 0.0f0, 24.0f0; default_value=0.0f0))
const attack = Ref(RotarySliderState(10.0f0, 0.0f0, 2000.0f0))
const release = Ref(RotarySliderState(300.0f0, 0.0f0, 5000.0f0))
const pan = Ref(RotarySliderState(Int, 0, -50, 50))
const volume = Ref(RotarySliderState(-6.0f0, -36.0f0, 6.0f0; default_value=0.0f0))
const dry_wet = Ref(RotarySliderState(Int, 100, 0, 100))

const KNOB = RotarySliderStyle(diameter=44.0f0, track_color=BORDER, fill_color=SECONDARY,
    body_color=RAISED, border_color=with_alpha(BORDER, 0.8f0), pointer_color=TEXT)
const KNOB_DRAGGING = RotarySliderStyle(diameter=44.0f0, track_color=BORDER, fill_color=SECONDARY,
    body_color=RAISED, border_color=SECONDARY, pointer_color=TEXT)
const BIG_KNOB = RotarySliderStyle(diameter=64.0f0, arc_width=5.0f0, track_color=BORDER, fill_color=PRIMARY,
    body_color=RAISED, border_color=with_alpha(BORDER, 0.8f0), pointer_color=TEXT, pointer_width=2.5f0)

centered(view) = IntrinsicHeight(AlignCenter(IntrinsicSize(view)))

# A knob with its name above and its value underneath, as on a device.
function knob(name, state::Ref, value_text; style=KNOB, kwargs...)
    IntrinsicColumn([
            centered(TextLabel(name; style=demo_muted_text(size_points=11))),
            centered(RotarySlider(state[]; style=style, dragging_style=KNOB_DRAGGING,
                on_state_change=s -> state[] = s, kwargs...)),
            centered(TextLabel(value_text; style=demo_text(size_points=12))),
        ], spacing=4.0f0)
end

frequency_text(fraction) = (hz = 20 * 1000^fraction; hz < 1000 ? "$(round(Int, hz)) Hz" : "$(round(hz / 1000; digits=2)) kHz")
time_text(ms) = ms < 1000 ? "$(round(Int, ms)) ms" : "$(round(ms / 1000; digits=2)) s"
pan_text(p) = p == 0 ? "C" : p < 0 ? "$(-p)L" : "$(p)R"
db_text(db) = "$(round(db; digits=1)) dB"

function group(title, knobs)
    Container(
        IntrinsicColumn([
                IntrinsicHeight(TextLabel(title; style=demo_title(size_points=13))),
                IntrinsicHeight(Row(knobs, spacing=8.0f0)),
            ], spacing=8.0f0),
        style=demo_card()
    )
end

function device()
    Container(
        IntrinsicColumn([
                IntrinsicHeight(TextLabel("Analog Voice"; style=demo_title())),
                IntrinsicHeight(Row([
                    group("Filter", [
                        knob("Cutoff", cutoff, frequency_text(cutoff[].value); style=BIG_KNOB),
                        knob("Res", resonance, "$(resonance[].value) %"),
                        knob("Drive", drive, db_text(drive[].value)),
                    ]),
                    group("Envelope", [
                        knob("Attack", attack, time_text(attack[].value)),
                        knob("Release", release, time_text(release[].value)),
                    ]),
                    group("Output", [
                        knob("Pan", pan, pan_text(pan[].value); bipolar=true),
                        knob("Volume", volume, db_text(volume[].value)),
                        knob("Dry/Wet", dry_wet, "$(dry_wet[].value) %"; steps=11),
                    ]),
                ], spacing=10.0f0)),
                IntrinsicHeight(TextLabel("Drag up or down · scroll · double-click to reset";
                    style=demo_muted_text(size_points=11))),
            ], spacing=10.0f0),
        style=demo_page()
    )
end

if get(ENV, "FUGL_DEMO_SCREENSHOT", "") != ""
    screenshot(device, ENV["FUGL_DEMO_SCREENSHOT"], 760, 240)
else
    Fugl.run(device, title="Rotary Slider Demo", window_width_points=760, window_height_points=240)
end
