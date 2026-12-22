using Fugl

# Whether each demo spinner is drawn: a spinner keeps no state, so stopping one is not drawing it.
spinning = [Ref(true) for _ in 1:4]
toggle_button_states = [Ref(InteractionState()) for _ in 1:4]

# Dark theme colors
const DARK_BG = Vec4f(0.15, 0.15, 0.18, 1.0)
const PRIMARY_TEXT = Vec4f(0.9, 0.9, 0.95, 1.0)
const DARK_ACCENT = Vec4f(0.4, 0.6, 0.9, 1.0)

spinner_style_large = TextStyle(size_points=24, color=DARK_ACCENT)
spinner_style_medium = TextStyle(size_points=18, color=PRIMARY_TEXT)
label_style = TextStyle(size_points=14, color=PRIMARY_TEXT)

container_style = ContainerStyle(
    background_color=DARK_BG,
    padding=20.0f0,
    corner_radius=8.0f0
)

function spinner_row(index::Int, spinner::AbstractView, label::String)
    toggle = TextButton(
        spinning[index][] ? "Stop" : "Start",
        on_click=() -> spinning[index][] = !spinning[index][],
        interaction_state=toggle_button_states[index][],
        on_interaction_state_change=(new_state) -> toggle_button_states[index][] = new_state
    )
    IntrinsicRow([
            FixedWidth(spinning[index][] ? spinner : Fugl.Empty(), 40.0f0),
            Fugl.TextLabel(label, style=label_style),
            FixedWidth(toggle, 60.0f0)
        ], spacing=10.0f0)
end

function create_spinner_demo()
    Card("Spinner Demo",
        IntrinsicColumn([
                IntrinsicHeight(
                    IntrinsicColumn([
                            spinner_row(1, Spinner(interval_seconds=0.1, text_style=spinner_style_large),
                                "Default Julia Mono Spinner (fast)"),
                            spinner_row(2, DotsSpinner(interval_seconds=0.15, text_style=spinner_style_large),
                                "Dots Spinner (medium)"),
                            spinner_row(3, ArrowsSpinner(interval_seconds=0.2, text_style=spinner_style_medium),
                                "Arrows Spinner (slow)"),
                            spinner_row(4, BarsSpinner(interval_seconds=0.25, text_style=spinner_style_medium),
                                "Bars Spinner (slowest)"),
                        ], spacing=15.0f0)
                ),
                IntrinsicHeight(
                    Fugl.TextLabel("Click Start/Stop buttons to control individual spinners",
                        style=TextStyle(size_points=12, color=Vec4f(0.7, 0.7, 0.7, 1.0)))
                )
            ], spacing=20.0f0),
        style=container_style,
        title_style=TextStyle(size_points=20, color=Vec4f(0.7, 0.7, 0.7, 1.0))
    )
end

spinner_demo() = create_spinner_demo()

# Run the demo
Fugl.run(spinner_demo,
    title="Spinner Component Demo",
    window_width_points=600,
    window_height_points=400,
    fps_overlay=false
)
