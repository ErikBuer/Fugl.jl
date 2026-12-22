# Spinner

The `Spinner` component displays an animated Unicode symbol that cycles through a sequence of characters, useful for indicating loading or processing states.

A spinner keeps no state: the symbol shown is read from the clock (`Fugl.spinner_frame`), so a spinner rebuilt every frame turns on its own, and every spinner of one symbol set turns in step.

## Built-in Symbol Sets

Fugl ships with several predefined symbol sequences. Each has a convenience constructor.

```@example Spinner
using Fugl
using Main.DocsPalette

label_style   = TextStyle(size_points = 14, color = TEXT)
spinner_style = TextStyle(size_points = 20, color = PRIMARY_LIGHT)

function MyApp()
    return Container(
        Container(
            IntrinsicColumn([
                IntrinsicRow([
                    FixedWidth(Spinner(text_style = spinner_style), 32.0f0),
                    Fugl.TextLabel("Spinner  (default)", style = label_style)
                ], spacing = 10.0f0),
                IntrinsicRow([
                    FixedWidth(DotsSpinner(text_style = spinner_style), 32.0f0),
                    Fugl.TextLabel("DotsSpinner", style = label_style)
                ], spacing = 10.0f0),
                IntrinsicRow([
                    FixedWidth(DotsLongSpinner(text_style = spinner_style), 32.0f0),
                    Fugl.TextLabel("DotsLongSpinner", style = label_style)
                ], spacing = 10.0f0),
                IntrinsicRow([
                    FixedWidth(CircleSpinner(text_style = spinner_style), 32.0f0),
                    Fugl.TextLabel("CircleSpinner", style = label_style)
                ], spacing = 10.0f0),
                IntrinsicRow([
                    FixedWidth(ArrowsSpinner(text_style = spinner_style), 32.0f0),
                    Fugl.TextLabel("ArrowsSpinner", style = label_style)
                ], spacing = 10.0f0),
                IntrinsicRow([
                    FixedWidth(BarsSpinner(text_style = spinner_style), 32.0f0),
                    Fugl.TextLabel("BarsSpinner", style = label_style)
                ], spacing = 10.0f0),
            ], spacing = 12.0f0),
            style = ContainerStyle(
                background_color = SURFACE,
                padding = 20.0f0
            )
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "spinner_types.svg", 812, 350);
nothing #hide
```

![Spinner Types](spinner_types.svg)

## Controlling a Spinner

A spinner has nothing to pause: to stop one, stop drawing it. Keep whether the work is running wherever the rest of the app's state lives, and build the spinner only while it is.

```@example Spinner
spinning      = Ref(true)
btn_state     = Ref(InteractionState())

spinner_style = TextStyle(size_points = 24, color = PRIMARY_LIGHT)
label_style   = TextStyle(size_points = 14, color = TEXT)

function MyApp()
    return Container(
        Container(
            IntrinsicRow([
                FixedWidth(
                    spinning[] ? Spinner(interval_seconds = 0.1, text_style = spinner_style) : Fugl.Empty(),
                    36.0f0
                ),
                Fugl.TextLabel("Loading…", style = label_style),
                FixedWidth(
                    TextButton(
                        spinning[] ? "Pause" : "Resume",
                        on_click = () -> spinning[] = !spinning[],
                        interaction_state            = btn_state[],
                        on_interaction_state_change  = (ns) -> btn_state[] = ns,
                        text_style                   = demo_text(),
                        container_style              = demo_button(),
                        hover_style                  = demo_button_hover(),
                        pressed_style                = demo_button_pressed()
                    ),
                    80.0f0
                )
            ], spacing = 12.0f0),
            style = ContainerStyle(
                background_color = SURFACE,
                padding          = 20.0f0
            )
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "spinner_control.svg", 812, 130);
nothing #hide
```

![Spinner with Control](spinner_control.svg)

## Custom Symbol Sequence

Pass any `Vector{Char}` to use a completely custom animation sequence.

```@example Spinner
pacman_symbols = ['𜱫', '𜱬', '𜱭', '𜱮']
spinner_style  = TextStyle(size_points = 28, color = PRIMARY_LIGHT)

function MyApp()
    return Container(
        Container(
            Spinner(
                pacman_symbols,
                interval_seconds = 0.08,
                text_style       = spinner_style
            ),
            style = ContainerStyle(
                background_color = SURFACE,
                padding          = 20.0f0
            )
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "spinner_custom.svg", 200, 130);
nothing #hide
```

![Custom Spinner](spinner_custom.svg)
