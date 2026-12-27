# Sliders

`HorizontalSlider` and `VerticalSlider` using `SliderState` and `SliderStyle`.

## Slider with State Management and Steps

``` @example SliderExample
using Fugl
using Main.DocsPalette

function slider_demo()
    # Slider states with different configurations
    continuous_state = Ref(SliderState(0.5, 0.0, 1.0))
    discrete_state = Ref(SliderState(50, 0, 100))
    stepped_state = Ref(SliderState(0.2, 0.0, 1.0))

    # Styles
    container_style = ContainerStyle(
        background_color=BACKGROUND,
        border_color=BORDER,
        border_width=1.0f0,
        corner_radius=8.0f0,
        padding=20.0f0
    )

    card_style = ContainerStyle(
        background_color=SURFACE,
        border_color=BORDER,
        border_width=1.0f0,
        corner_radius=8.0f0
    )

    label_style = TextStyle(
        color=TEXT,
        size_points=16
    )

    card_title_style = TextStyle(
        color=TEXT,
        size_points=16
    )

    slider_style = SliderStyle(
        background_color=RAISED,
        handle_color=PRIMARY_LIGHT,
        border_color=BORDER,
        border_width=1.0f0,
        radius=4.0f0,
        fill_color=with_alpha(PRIMARY_LIGHT, 0.6),
        marker_color=with_alpha(TEXT, 0.8)
    )

    # Focused style - lighter colors for hover state
    focused_slider_style = SliderStyle(
        background_color=RAISED,
        handle_color=PRIMARY_LIGHT,
        border_color=BORDER,
        border_width=1.5f0,
        radius=4.0f0,
        fill_color=with_alpha(PRIMARY_LIGHT, 0.8),
        marker_color=TEXT
    )

    # Dragging style - blue accent for active dragging
    dragging_slider_style = SliderStyle(
        background_color=RAISED,
        handle_color=PRIMARY_LIGHT,
        border_color=PRIMARY_LIGHT,
        border_width=2.0f0,
        radius=4.0f0,
        fill_color=with_alpha(PRIMARY_LIGHT, 0.8),
        marker_color=TEXT
    )

    Container(
        IntrinsicColumn([
            # Continuous slider with interaction styles
            Card(
                "Interactive Slider with State Styles",
                Column([
                    HorizontalSlider(
                        continuous_state[];
                        style=slider_style,
                        focused_style=focused_slider_style,
                        dragging_style=dragging_slider_style,
                        on_state_change=(new_state) -> continuous_state[] = new_state,
                        on_change=(new_value) -> println("Continuous: ", new_value)
                    ),
                    TextLabel("Value: $(round(continuous_state[].value, digits=3))", style=label_style),
                    TextLabel("Hover and drag to see different styles!", style=TextStyle(color=TEXT, size_points=12))
                ]),
                style=card_style,
                title_style=card_title_style
            ),

            # Continuous slider
            Card(
                "Continuous Slider",
                Column([
                    HorizontalSlider(
                        continuous_state[];
                        style=slider_style,
                        on_state_change=(new_state) -> continuous_state[] = new_state,
                        on_change=(new_value) -> println("Continuous: ", new_value)
                    ),
                    TextLabel("Value: $(round(continuous_state[].value, digits=3))", style=label_style)
                ]),
                style=card_style,
                title_style=card_title_style
            ),

            # Discrete steps slider
            Card(
                "Discrete Steps (10 steps)",
                Column([
                    HorizontalSlider(
                        discrete_state[];
                        steps=11,  # 11 positions = 10 intervals
                        style=slider_style,
                        on_state_change=(new_state) -> discrete_state[] = new_state,
                        on_change=(new_value) -> println("Discrete: ", new_value)
                    ),
                    TextLabel("Value: $(Int(discrete_state[].value))", style=label_style)
                ]),
                style=card_style,
                title_style=card_title_style
            ),

            # Fixed step size slider
            Card(
                "Fixed Step Size (0.1)",
                Column([
                    HorizontalSlider(
                        stepped_state[];
                        steps=0.1,  # Step by 0.1
                        style=slider_style,
                        on_state_change=(new_state) -> stepped_state[] = new_state,
                        on_change=(new_value) -> println("Stepped: ", new_value)
                    ),
                    TextLabel("Value: $(stepped_state[].value)", style=label_style)
                ]),
                style=card_style,
                title_style=card_title_style
            )
        ], spacing=20),
        style=container_style
    )
end

screenshot(slider_demo, "slider.svg", 812, 500);
nothing #hide
```

![Slider Example](slider.svg)

## RGB Color Picker with Hidden Step Markers

``` @example SliderRGB
using Fugl
using Main.DocsPalette

# RGB color states
rgb_r_state = Ref(SliderState(Int, 200, 0, 255))
rgb_g_state = Ref(SliderState(Int, 50, 0, 255))
rgb_b_state = Ref(SliderState(Int, 150, 0, 255))

# Styles
container_style = ContainerStyle(
    background_color=BACKGROUND,
    border_color=BORDER,
    border_width=1.0f0,
    corner_radius=8.0f0,
    padding=20.0f0
)

card_style = ContainerStyle(
    background_color=SURFACE,
    border_color=BORDER,
    border_width=1.0f0,
    corner_radius=8.0f0
)

# Color-themed slider styles with NO step markers (marker_color=nothing)
red_slider_style = SliderStyle(
    background_color=RAISED,
    handle_color=DANGER,
    border_color=DANGER,
    border_width=1.0f0,
    radius=4.0f0,
    fill_color=with_alpha(DANGER, 0.7),
    marker_color=nothing,  # Hidden step markers
    track_height=18.0f0,
    handle_width=14.0f0
)

green_slider_style = SliderStyle(
    background_color=RAISED,
    handle_color=PRIMARY,
    border_color=PRIMARY,
    border_width=1.0f0,
    radius=4.0f0,
    fill_color=with_alpha(PRIMARY, 0.7),
    marker_color=nothing,  # Hidden step markers
    track_height=18.0f0,
    handle_width=14.0f0
)

blue_slider_style = SliderStyle(
    background_color=RAISED,
    handle_color=PRIMARY_LIGHT,
    border_color=BORDER,
    border_width=1.0f0,
    radius=4.0f0,
    fill_color=with_alpha(PRIMARY_LIGHT, 0.7),
    marker_color=nothing,  # Hidden step markers
    track_height=18.0f0,
    handle_width=14.0f0
)

function rgb_color_picker_demo()
    Card(
        "RGB Color Picker",
        IntrinsicColumn([
            # Red slider
            Row([
                Container(
                    TextLabel("R:", style=TextStyle(color=DANGER, size_points=16)),
                    style=ContainerStyle(padding=5.0f0, background_color=with_alpha(BACKGROUND, 0))
                ),
                HorizontalSlider(
                    rgb_r_state[];
                    steps=256,  # 0-255 steps, but markers are hidden
                    style=red_slider_style,
                    on_state_change=(new_state) -> rgb_r_state[] = new_state
                ),
                Container(
                    TextLabel("$(rgb_r_state[].value)", style=TextStyle(size_points=14, color=TEXT)),
                    style=ContainerStyle(padding=5.0f0, background_color=with_alpha(BACKGROUND, 0))
                )
            ]),

            # Green slider
            Row([
                Container(
                    TextLabel("G:", style=TextStyle(color=PRIMARY, size_points=16)),
                    style=ContainerStyle(padding=5.0f0, background_color=with_alpha(BACKGROUND, 0))
                ),
                HorizontalSlider(
                    rgb_g_state[];
                    steps=256,  # 0-255 steps, but markers are hidden
                    style=green_slider_style,
                    on_state_change=(new_state) -> rgb_g_state[] = new_state
                ),
                Container(
                    TextLabel("$(rgb_g_state[].value)", style=TextStyle(size_points=14, color=TEXT)),
                    style=ContainerStyle(padding=5.0f0, background_color=with_alpha(BACKGROUND, 0))
                )
            ]),

            # Blue slider
            Row([
                Container(
                    TextLabel("B:", style=TextStyle(color=PRIMARY_LIGHT, size_points=16)),
                    style=ContainerStyle(padding=5.0f0, background_color=with_alpha(BACKGROUND, 0))
                ),
                HorizontalSlider(
                    rgb_b_state[];
                    steps=256,  # 0-255 steps, but markers are hidden
                    style=blue_slider_style,
                    on_state_change=(new_state) -> rgb_b_state[] = new_state
                ),
                Container(
                    TextLabel("$(rgb_b_state[].value)", style=TextStyle(size_points=14, color=TEXT)),
                    style=ContainerStyle(padding=5.0f0, background_color=with_alpha(BACKGROUND, 0))
                )
            ]),

            # Color preview
            FixedHeight(
                Container(
                    TextLabel(
                        "RGB($(rgb_r_state[].value), $(rgb_g_state[].value), $(rgb_b_state[].value))",
                        style=TextStyle(color=TEXT, size_points=16)
                    ),
                    style=ContainerStyle(
                        background_color=Vec4f(
                            rgb_r_state[].value / 255.0f0,
                            rgb_g_state[].value / 255.0f0,
                            rgb_b_state[].value / 255.0f0,
                            1.0
                        ),
                        border_color=BORDER,
                        border_width=2.0f0,
                        corner_radius=5.0f0,
                        padding=15.0f0
                    )
                ),
                50.0f0
            ),

            TextLabel(
                "Note: Step markers are hidden (marker_color=nothing) for clean appearance", 
                style=TextStyle(color=TEXT, size_points=12)
            )
        ], spacing=15),
        style=card_style,
        title_style=TextStyle(color=TEXT, size_points=16)
    )
end

screenshot(rgb_color_picker_demo, "slider_rgb.svg", 812, 400);
nothing #hide
```

![RGB Color Picker](slider_rgb.svg)



## Slider Sizing and Styling

``` @example SliderSizes
using Fugl
using Main.DocsPalette

# States for different sized sliders
small_state = Ref(SliderState(0.3, 0.0, 1.0))
default_state = Ref(SliderState(0.5, 0.0, 1.0))
large_state = Ref(SliderState(0.7, 0.0, 1.0))
custom_state = Ref(SliderState(0.4, 0.0, 1.0))

# Styles
container_style = ContainerStyle(
    background_color=BACKGROUND,
    border_color=BORDER,
    border_width=1.0f0,
    corner_radius=8.0f0,
    padding=20.0f0
)

card_style = ContainerStyle(
    background_color=SURFACE,
    border_color=BORDER,
    border_width=1.0f0,
    corner_radius=8.0f0
)

label_style = TextStyle(
    color=TEXT,
    size_points=14
)

card_title_style = TextStyle(
    color=TEXT,
    size_points=16
)

# Small slider style
small_slider_style = SliderStyle(
    background_color=RAISED,
    handle_color=PRIMARY_LIGHT,
    border_color=BORDER,
    border_width=1.0f0,
    radius=2.0f0,
    fill_color=with_alpha(PRIMARY_LIGHT, 0.6),
    marker_color=with_alpha(TEXT, 0.8),
    track_height=12.0f0,     # Smaller track
    handle_width=8.0f0,      # Smaller handle
    handle_height_offset=2.0f0,
    min_width=40.0f0
)

# Default slider style
default_slider_style = SliderStyle(
    background_color=RAISED,
    handle_color=PRIMARY_LIGHT,
    border_color=BORDER,
    border_width=1.0f0,
    radius=4.0f0,
    fill_color=with_alpha(PRIMARY_LIGHT, 0.6),
    marker_color=with_alpha(TEXT, 0.8)
)

# Large slider style
large_slider_style = SliderStyle(
    background_color=RAISED,
    handle_color=PRIMARY_LIGHT,
    border_color=BORDER,
    border_width=2.0f0,
    radius=6.0f0,
    fill_color=with_alpha(PRIMARY_LIGHT, 0.6),
    marker_color=with_alpha(TEXT, 0.8),
    track_height=32.0f0,     # Larger track
    handle_width=18.0f0,     # Larger handle
    handle_height_offset=6.0f0,
    min_width=80.0f0
)

# Custom styled slider
custom_slider_style = SliderStyle(
    background_color=RAISED,
    handle_color=PRIMARY,
    border_color=PRIMARY,
    border_width=1.5f0,
    radius=8.0f0,
    fill_color=with_alpha(PRIMARY, 0.7),
    marker_color=with_alpha(PRIMARY, 0.9),
    track_height=24.0f0,
    handle_width=14.0f0,
    handle_height_offset=8.0f0,
    min_width=60.0f0
)


function slider_sizing_demo()  
    Container(
        IntrinsicColumn([
            Card(
                "Small Slider (12px height)",
                Column([
                    HorizontalSlider(
                        small_state[];
                        steps=5,
                        style=small_slider_style,
                        on_state_change=(new_state) -> small_state[] = new_state
                    ),
                    TextLabel("Value: $(round(small_state[].value, digits=2))", style=label_style)
                ]),
                style=card_style,
                title_style=card_title_style
            ),

            Card(
                "Default Slider (20px height)",
                Column([
                    HorizontalSlider(
                        default_state[];
                        steps=10,
                        style=default_slider_style,
                        on_state_change=(new_state) -> default_state[] = new_state
                    ),
                    TextLabel("Value: $(round(default_state[].value, digits=2))", style=label_style)
                ]),
                style=card_style,
                title_style=card_title_style
            ),

            Card(
                "Large Slider (32px height)",
                Column([
                    HorizontalSlider(
                        large_state[];
                        steps=8,
                        style=large_slider_style,
                        on_state_change=(new_state) -> large_state[] = new_state
                    ),
                    TextLabel("Value: $(round(large_state[].value, digits=2))", style=label_style)
                ]),
                style=card_style,
                title_style=card_title_style
            ),

            Card(
                "Custom Green Slider (24px height)",
                Column([
                    HorizontalSlider(
                        custom_state[];
                        steps=6,
                        style=custom_slider_style,
                        on_state_change=(new_state) -> custom_state[] = new_state
                    ),
                    TextLabel("Value: $(round(custom_state[].value, digits=2))", style=label_style)
                ]),
                style=card_style,
                title_style=card_title_style
            )
        ], spacing=20),
        style=container_style
    )
end

screenshot(slider_sizing_demo, "slider_sizes.svg", 812, 480);
nothing #hide
```

![Slider Sizing Examples](slider_sizes.svg)

## VerticalSlider: an equalizer

`VerticalSlider` is `HorizontalSlider` stood upright: the minimum at the bottom, the maximum at the top,
the fill rising from the bottom. It takes the same `SliderState` and `SliderStyle`, the style's sizes
read across: `track_height` is the track's width, `handle_width` the handle's height, and
`min_width` the slider's minimum height. It keeps its own width and takes the height it is given, so
in an `IntrinsicColumn` it fills what the labels leave.

``` @example SliderEqualizer
using Fugl
using Main.DocsPalette

bands = ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
band_states = [Ref(SliderState(Float32(g), -12.0f0, 12.0f0)) for g in (4, 3, 1, 0, -2, -1, 1, 3, 5, 6)]
master_state = Ref(SliderState(Int, 80, 0, 100))

band_slider = demo_slider(radius=1.5f0, track_height=14.0f0, handle_width=10.0f0)
master_slider = demo_slider(radius=1.5f0, track_height=20.0f0, handle_width=14.0f0,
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
    faders = [fader(bands[i], string(round(band_states[i][].value; digits=1)),
                  VerticalSlider(band_states[i][]; steps=25, style=band_slider,
                      on_state_change=s -> band_states[i][] = s))
              for i in eachindex(bands)]
    master = fader("Master", "$(master_state[].value) %",
        VerticalSlider(master_state[]; style=master_slider,
            on_state_change=s -> master_state[] = s))

    Container(
        IntrinsicColumn([
                IntrinsicHeight(TextLabel("Equalizer (dB)"; style=demo_title())),
                Row([faders..., master], spacing=6.0f0),
            ], spacing=10.0f0),
        style=demo_page()
    )
end

screenshot(equalizer, "slider_equalizer.svg", 700, 360);
nothing #hide
```

![Equalizer of vertical sliders](slider_equalizer.svg)

## RotarySlider

`RotarySlider`, lika a knob, as on a synthesizer.

``` @example SliderRotary
using Fugl
using Main.DocsPalette

# A synthesizer's device panel, the knobs in groups. Drag a knob up or down, scroll over it, or
# double-click it to return it to its default.
cutoff = Ref(RotarySliderState(0.6f0, 0.0f0, 1.0f0))          # Mapped to 20 Hz … 20 kHz
resonance = Ref(RotarySliderState(Int, 30, 0, 100; default_value=0))
drive = Ref(RotarySliderState(4.0f0, 0.0f0, 24.0f0; default_value=0.0f0))
attack = Ref(RotarySliderState(10.0f0, 0.0f0, 2000.0f0))
release = Ref(RotarySliderState(300.0f0, 0.0f0, 5000.0f0))
pan = Ref(RotarySliderState(Int, 0, -50, 50))
volume = Ref(RotarySliderState(-6.0f0, -36.0f0, 6.0f0; default_value=0.0f0))
dry_wet = Ref(RotarySliderState(Int, 100, 0, 100))

KNOB = RotarySliderStyle(diameter=44.0f0, track_color=BORDER, fill_color=SECONDARY,
    body_color=RAISED, border_color=with_alpha(BORDER, 0.8f0), pointer_color=TEXT)
KNOB_DRAGGING = RotarySliderStyle(diameter=44.0f0, track_color=BORDER, fill_color=SECONDARY,
    body_color=RAISED, border_color=SECONDARY, pointer_color=TEXT)
BIG_KNOB = RotarySliderStyle(diameter=64.0f0, arc_width=5.0f0, track_color=BORDER, fill_color=PRIMARY,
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

screenshot(device, "slider_rotary.svg", 760, 240);
nothing #hide
```

![Device panel of rotary sliders](slider_rotary.svg)
