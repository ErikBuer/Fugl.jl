# TextButton

## Basic TextButton (No Interaction Styling)

``` @example TextButtonExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        TextButton("Basic Button",
            on_click=() -> println("Basic button clicked"),
            text_style = TextStyle(size_points=16, color=TEXT),
            container_style = demo_button(padding = 12.0f0, corner_radius = 4.0f0)
        ),
        style = ContainerStyle(
            background_color = BACKGROUND,
            padding = 20.0f0
        )
    )
end

screenshot(MyApp, "textButton.svg", 812, 150);
nothing #hide
```

![Text Button](textButton.svg)

*Note: This example doesn't use InteractionState, so hover and pressed styling won't work.*

## TextButton with InteractionState

``` @example TextButtonInteractive
using Fugl
using Main.DocsPalette

# State for managing button interaction
button_interaction = Ref(InteractionState())

# Normal button style
normal_style = demo_button(padding = 12.0f0)

# Hover style
hover_style = demo_button_hover(padding = 12.0f0)

# Pressed style
pressed_style = demo_button_pressed(padding = 12.0f0)

text_style = TextStyle(
    color = TEXT,
    size_points = 16
)

function MyApp()   
    Container(
        AlignCenter(
            FixedSize(
                TextButton("Interactive Button",
                    on_click=() -> println("Interactive button clicked!"),
                    text_style = text_style,
                    container_style = normal_style,
                    hover_style = hover_style,
                    pressed_style = pressed_style,
                    interaction_state = button_interaction[],
                    on_interaction_state_change = (new_state) -> button_interaction[] = new_state
                ),
                200, 50
            )
        ),
        style = ContainerStyle(
            background_color = BACKGROUND,
            padding = 20.0f0
        )
    )
end

screenshot(MyApp, "interactive_text_button.svg", 812, 150);
nothing #hide
```

![Interactive Text Button](interactive_text_button.svg)

## Interaction States

``` @example DarkTextButtonExample
using Fugl
using Main.DocsPalette

# State for managing button interactions
button1_interaction = Ref(InteractionState())
button2_interaction = Ref(InteractionState())
button3_interaction = Ref(InteractionState())

# Green button styles
green_normal = ContainerStyle(
    background_color = PRIMARY,
    border_color = PRIMARY,
    border_width = 2.0f0,
    padding = 10.0f0,
    corner_radius = 8.0f0
)

green_hover = ContainerStyle(
    background_color = PRIMARY,
    border_color = PRIMARY,
    border_width = 2.0f0,
    padding = 10.0f0,
    corner_radius = 8.0f0
)

green_pressed = ContainerStyle(
    background_color = PRIMARY,
    border_color = PRIMARY,
    border_width = 2.0f0,
    padding = 10.0f0,
    corner_radius = 8.0f0
)

# Orange button styles
orange_normal = ContainerStyle(
    background_color = SECONDARY,
    border_color = SECONDARY,
    border_width = 2.0f0,
    padding = 10.0f0,
    corner_radius = 8.0f0
)

orange_hover = ContainerStyle(
    background_color = SECONDARY,
    border_color = SECONDARY,
    border_width = 2.0f0,
    padding = 10.0f0,
    corner_radius = 8.0f0
)

orange_pressed = ContainerStyle(
    background_color = SECONDARY,
    border_color = SECONDARY,
    border_width = 2.0f0,
    padding = 10.0f0,
    corner_radius = 8.0f0
)

# Red button styles
red_normal = ContainerStyle(
    background_color = DANGER,
    border_color = DANGER,
    border_width = 2.0f0,
    padding = 10.0f0,
    corner_radius = 8.0f0
)

red_hover = ContainerStyle(
    background_color = DANGER,
    border_color = DANGER,
    border_width = 2.0f0,
    padding = 10.0f0,
    corner_radius = 8.0f0
)

red_pressed = ContainerStyle(
    background_color = DANGER,
    border_color = DANGER,
    border_width = 2.0f0,
    padding = 10.0f0,
    corner_radius = 8.0f0
)

button_text_style = TextStyle(
    color = TEXT,
    size_points = 14
)

function MyApp()

    # Dark background container
    Container(
        IntrinsicColumn([
            # Success button
            AlignCenter(
                FixedSize(
                    TextButton("Success",
                        on_click=() -> println("Success button clicked"),
                        text_style = button_text_style,
                        container_style = green_normal,
                        hover_style = green_hover,
                        pressed_style = green_pressed,
                        interaction_state = button1_interaction[],
                        on_interaction_state_change = (new_state) -> button1_interaction[] = new_state
                    ),
                    120, 40
                )
            ),

            # Warning button
            AlignCenter(
                FixedSize(
                    TextButton("Warning",
                        on_click=() -> println("Warning button clicked"),
                        text_style = button_text_style,
                        container_style = orange_normal,
                        hover_style = orange_hover,
                        pressed_style = orange_pressed,
                        interaction_state = button2_interaction[],
                        on_interaction_state_change = (new_state) -> button2_interaction[] = new_state
                    ),
                    120, 40
                )
            ),

            # Danger button
            AlignCenter(
                FixedSize(
                    TextButton("Danger",
                        on_click=() -> println("Danger button clicked"),
                        text_style = button_text_style,
                        container_style = red_normal,
                        hover_style = red_hover,
                        pressed_style = red_pressed,
                        interaction_state = button3_interaction[],
                        on_interaction_state_change = (new_state) -> button3_interaction[] = new_state
                    ),
                    120, 40
                )
            )
        ], spacing=15.0f0),
        style = ContainerStyle(
            background_color = BACKGROUND,
            padding = 20.0f0,
            corner_radius = 8.0f0
        )
    )
end

screenshot(MyApp, "dark_interactive_text_buttons.svg", 812, 250);
nothing #hide
```

![Dark Interactive Text Buttons](dark_interactive_text_buttons.svg)

## Disabled Button

``` @example DisabledButtonExample
using Fugl
using Main.DocsPalette

const BUTTON_STYLE = demo_button()

const BUTTON_HOVER_STYLE = demo_button_hover()

const BUTTON_PRESSED_STYLE = demo_button_pressed()

const BUTTON_DISABLED_STYLE = demo_button_disabled()

const CARD_STYLE = demo_card()

const TITLE_STYLE = demo_title()

# Text styles
const LIGHT_TEXT_STYLE = TextStyle(color=TEXT)
const DISABLED_TEXT_STYLE = demo_muted_text()

# Button interaction states
enabled_button_state = Ref(InteractionState())

function MyApp()
    Card(
        "Dark Mode Button States",
        Column(
            [
                # Interactive button (enabled)
                TextButton("Interactive Button",
                    on_click=() -> println("Interactive button clicked!"),
                    container_style=BUTTON_STYLE,
                    hover_style=BUTTON_HOVER_STYLE,
                    pressed_style=BUTTON_PRESSED_STYLE,
                    text_style=LIGHT_TEXT_STYLE,
                    interaction_state=enabled_button_state[],
                    on_interaction_state_change=(new_state) -> enabled_button_state[] = new_state
                ),

                # Disabled button
                TextButton("Disabled Button",
                    disabled=true,
                    on_click=() -> println("This shouldn't print - button is disabled"),
                    container_style=BUTTON_STYLE,
                    hover_style=BUTTON_HOVER_STYLE,
                    pressed_style=BUTTON_PRESSED_STYLE,
                    disabled_style=BUTTON_DISABLED_STYLE,
                    text_style=LIGHT_TEXT_STYLE,
                    disabled_text_style=DISABLED_TEXT_STYLE
                ),
            ],
            spacing=12.0f0),
        style=CARD_STYLE,
        title_style=TITLE_STYLE
    )
end

screenshot(MyApp, "disabled_button.svg", 812, 250);
nothing #hide
```

![Dark Interactive Text Buttons](disabled_button.svg)

## Hover and Press States

Demonstrates all available interaction-state combinations: hover + press, hover only, press only, no effects, and custom per-state colors.

``` @example HoverDemoExample
using Fugl
using Fugl: Text
using Main.DocsPalette

const DEFAULT_BTN_STYLE = demo_button()
const DEFAULT_HOVER_STYLE = demo_button_hover()
const DEFAULT_PRESSED_STYLE = demo_button_pressed()

# Custom button: gray → blue on hover → red on press
const CUSTOM_BTN_STYLE = demo_button(border_width=2.0f0, padding=14.0f0, corner_radius=8.0f0)
const CUSTOM_HOVER_STYLE = demo_button(background_color=PRIMARY, border_color=PRIMARY_LIGHT,
    border_width=2.0f0, padding=14.0f0, corner_radius=8.0f0)
const CUSTOM_PRESSED_STYLE = demo_button(background_color=DANGER, border_color=DANGER,
    border_width=3.0f0, padding=14.0f0, corner_radius=8.0f0)

const BTN_TEXT_STYLE    = TextStyle(color=TEXT, size_points=14)
const CUSTOM_TEXT_STYLE = TextStyle(color=TEXT, size_points=14)
const TITLE_TEXT_STYLE  = TextStyle(color=TEXT, size_points=16)
const INFO_TEXT_STYLE   = TextStyle(color=TEXT, size_points=12)
const HINT_TEXT_STYLE   = TextStyle(color=MUTED, size_points=10)

const INFO_BOX_STYLE = ContainerStyle(
    background_color=RAISED, padding=8.0f0,
    corner_radius=4.0f0, border_color=BORDER, border_width=1.0f0
)

# Per-button interaction states
btn1_state = Ref(InteractionState())
btn2_state = Ref(InteractionState())
btn3_state = Ref(InteractionState())
btn4_state = Ref(InteractionState())
btn5_state = Ref(InteractionState())

function MyApp()
    Card("Hover & Press Demo",
        IntrinsicColumn([
            # Hover + press feedback
            TextButton("Hover + Press",
                container_style=DEFAULT_BTN_STYLE,
                hover_style=DEFAULT_HOVER_STYLE,
                pressed_style=DEFAULT_PRESSED_STYLE,
                text_style=BTN_TEXT_STYLE,
                interaction_state=btn1_state[],
                on_interaction_state_change=(s) -> btn1_state[] = s
            ),

            # Hover feedback only
            TextButton("Hover Only",
                container_style=DEFAULT_BTN_STYLE,
                hover_style=DEFAULT_HOVER_STYLE,
                text_style=BTN_TEXT_STYLE,
                interaction_state=btn2_state[],
                on_interaction_state_change=(s) -> btn2_state[] = s
            ),

            # Press feedback only
            TextButton("Press Only",
                container_style=DEFAULT_BTN_STYLE,
                pressed_style=DEFAULT_PRESSED_STYLE,
                text_style=BTN_TEXT_STYLE,
                interaction_state=btn3_state[],
                on_interaction_state_change=(s) -> btn3_state[] = s
            ),

            # No interaction styling
            TextButton("No Effects", container_style=DEFAULT_BTN_STYLE, text_style=BTN_TEXT_STYLE),

            # Custom per-state colors (surface → blue → red)
            TextButton("Custom Blue/Red",
                container_style=CUSTOM_BTN_STYLE,
                hover_style=CUSTOM_HOVER_STYLE,
                pressed_style=CUSTOM_PRESSED_STYLE,
                text_style=CUSTOM_TEXT_STYLE,
                interaction_state=btn4_state[],
                on_interaction_state_change=(s) -> btn4_state[] = s
            ),

            # on_click and on_mouse_down callbacks
            TextButton("Click & Mouse-Down Callbacks",
                container_style=DEFAULT_BTN_STYLE,
                hover_style=DEFAULT_HOVER_STYLE,
                pressed_style=DEFAULT_PRESSED_STYLE,
                text_style=BTN_TEXT_STYLE,
                interaction_state=btn5_state[],
                on_interaction_state_change=(s) -> btn5_state[] = s,
                on_click=() -> println("Clicked!"),
                on_mouse_down=() -> println("Mouse down!")
            ),

            Fugl.Text("Check the console for callback output", style=INFO_TEXT_STYLE),
            Container(
                Text("Pressed style activates immediately; hover activates on mouse-over",
                    style=HINT_TEXT_STYLE),
                style=INFO_BOX_STYLE
            ),
        ], spacing=12.0f0),
        style=demo_card(),
        title_style=TITLE_TEXT_STYLE
    )
end

screenshot(MyApp, "hover_press_demo.svg", 650, 500);
nothing #hide
```

![Hover and Press Demo](hover_press_demo.svg)
