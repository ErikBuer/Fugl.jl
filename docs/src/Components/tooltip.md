# Tooltip

The `Tooltip` component provides overlay tooltips that appear when hovering over wrapped components. It uses a wrapper pattern similar to the Modal component, making it easy to add tooltips to any component.

## Basic Tooltip

```@example Tooltip
using Fugl
using Fugl: Tooltip, TooltipStyle, Card
using Main.DocsPalette

# Card style
card_style = ContainerStyle(
    background_color = SURFACE,
    border_color = BORDER,
    border_width = 1.5f0,
    corner_radius = 0.0f0,
    padding = 15.0f0
)

# Title style
card_title_style = TextStyle(
    size_points = 18,
    color = TEXT
)

# Persistent state (essential for timing-based tooltips)
tooltip_state = Ref(TooltipState(is_visible=true))

function MyApp()
    # Container
    Card(
        "Basic Tooltip Demo",
        Container(
            IntrinsicColumn([
                Fugl.TextLabel("Hover over the button below to see a basic tooltip:", 
                        style=TextStyle(color=TEXT)),
                Tooltip(
                    "This is a helpful tooltip!",
                    Container(
                        Fugl.TextLabel("Hover Me", style=TextStyle(color=TEXT)),
                        style=ContainerStyle(
                            background_color=PRIMARY_LIGHT,
                            padding=15.0f0,
                            corner_radius=8.0f0
                        )
                    ),
                    position=:top,
                    show_delay=0.3,
                    hide_delay=0.1,
                    state=tooltip_state[],
                    on_state_change=(new_state) -> tooltip_state[] = new_state
                )
            ], spacing=15.0f0),
            style=ContainerStyle(
                background_color=SURFACE,
                padding=20.0f0
            )
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "tooltip_basic.svg", 400, 200)
nothing # hide
```

![Basic Tooltip](tooltip_basic.svg)

## Positioned Tooltips

```@example Tooltip
using Fugl: Tooltip, TooltipStyle, Card
using Main.DocsPalette

# Persistent states for each tooltip
tooltip1_state = Ref(TooltipState(is_visible=true))
tooltip2_state = Ref(TooltipState(is_visible=true)) 
tooltip3_state = Ref(TooltipState(is_visible=true))
tooltip4_state = Ref(TooltipState(is_visible=true))

# Button style for dark theme
button_style = demo_button(padding=15.0f0, corner_radius=8.0f0)

# Card style
card_style = ContainerStyle(
    background_color = SURFACE,
    border_color = BORDER,
    border_width = 1.5f0,
    corner_radius = 0.0f0,
    padding = 15.0f0
)

# Title style
card_title_style = TextStyle(
    size_points = 18,
    color = TEXT
)

function MyApp()
    Card(
        "Tooltip Positioning",
        Container(
            IntrinsicColumn([
                Fugl.TextLabel("Tooltips can be positioned on different sides:", 
                        style=TextStyle(color=TEXT)),
                IntrinsicColumn([
                    Tooltip(
                        "I appear above!",
                        Container(
                            Fugl.TextLabel("Top", style=TextStyle(color=TEXT)),
                            style=button_style
                        ),
                        position=:top,
                        show_delay=0.3,
                        hide_delay=0.1,
                        style=TooltipStyle(
                            background_color=with_alpha(DANGER, 0.95),
                            text_style=TextStyle(color=TEXT)
                        ),
                        state=tooltip1_state[],
                        on_state_change=(new_state) -> tooltip1_state[] = new_state
                    ),

                    # Bottom tooltip
                    Tooltip(
                        "I appear below!",
                        Container(
                            Fugl.TextLabel("Bottom", style=TextStyle(color=TEXT)),
                            style=button_style
                        ),
                        position=:bottom,
                        show_delay=0.3,
                        hide_delay=0.1,
                        style=TooltipStyle(
                            background_color=with_alpha(PRIMARY_LIGHT, 0.95),
                            text_style=TextStyle(color=TEXT)
                        ),
                        state=tooltip4_state[],
                        on_state_change=(new_state) -> tooltip4_state[] = new_state
                    )
                ], spacing=5.0f0)
            ], spacing=5.0f0),
            style=ContainerStyle(
                background_color=SURFACE,
                padding=30.0f0
            )
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "tooltip_positioning.svg", 600, 400)  
nothing # hide
```

![Positioned Tooltips](tooltip_positioning.svg)

## Timing and Delay Customization

```@example Tooltip
using Fugl: Tooltip, TooltipStyle, Card
using Main.DocsPalette

# Card style
card_style = ContainerStyle(
    background_color = SURFACE,
    border_color = BORDER,
    border_width = 1.5f0,
    corner_radius = 0.0f0,
    padding = 15.0f0
)

# Title style
card_title_style = TextStyle(
    size_points = 18,
    color = TEXT
)

# States with different timing
fast_tooltip_state = Ref(TooltipState(is_visible=true))
slow_tooltip_state = Ref(TooltipState(is_visible=true))

function MyApp()
    Card(
        "Tooltip Timing Control",
        Container(
            IntrinsicColumn([
                Fugl.TextLabel("Tooltip show and hide delays can be customized:", 
                        style=TextStyle(color=TEXT)),

                IntrinsicRow([
                    # Fast tooltip
                    Tooltip(
                        "I appear quickly (0.1s) and hide quickly too!",
                        Container(
                            Fugl.TextLabel("Fast Tooltip", style=TextStyle(color=TEXT)),
                            style=ContainerStyle(
                                background_color=SECONDARY,
                                padding=15.0f0,
                                corner_radius=6.0f0
                            )
                        ),
                        style=TooltipStyle(
                            width=200.0f0,
                            background_color=with_alpha(SECONDARY, 0.95),
                            text_style=TextStyle(color=TEXT)
                        ),
                        position=:top,
                        show_delay=0.1,
                        hide_delay=0.1,
                        state=fast_tooltip_state[],
                        on_state_change=(new_state) -> fast_tooltip_state[] = new_state
                    ),

                    # Slow tooltip  
                    Tooltip(
                        "I take a full second to appear (1.0s show delay) but hide after 0.5s.",
                        Container(
                            Fugl.TextLabel("Slow Tooltip", style=TextStyle(color=TEXT)),
                            style=ContainerStyle(
                                background_color=PRIMARY_LIGHT,
                                padding=15.0f0,
                                corner_radius=6.0f0
                            )
                        ),
                        style=TooltipStyle(
                            width=220.0f0,
                            background_color=with_alpha(PRIMARY_LIGHT, 0.95),
                            text_style=TextStyle(color=TEXT)
                        ),
                        position=:top,
                        show_delay=1.0,
                        hide_delay=0.5,
                        state=slow_tooltip_state[],
                        on_state_change=(new_state) -> slow_tooltip_state[] = new_state
                    )
                ], spacing=50.0f0)
            ], spacing=20.0f0),
            style=ContainerStyle(
                background_color=SURFACE,
                padding=30.0f0
            )
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "tooltip_timing.svg", 600, 300)
nothing # hide
```

![Tooltip Timing](tooltip_timing.svg)
