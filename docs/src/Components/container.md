# Container

`BaseContainer` is the most basic UI component.

``` @example ContainerExample
using Fugl
using Main.DocsPalette

function MyApp()
    return Container(
        BaseContainer(style=demo_card()),
        style=demo_page()
    )
end

screenshot(MyApp, "container.svg", 400, 340);
nothing #hide
```

![Container](container.svg)

You can add a child component to a cointainer, as such:

``` @example ContainerExample
function MyApp()
    BaseContainer(
        BaseContainer(style=demo_card()),
        style=demo_page()
    )
end

screenshot(MyApp, "container_child.svg", 400, 300);
nothing #hide
```

![Container](container_child.svg)

## Style

``` @example ContainerExample
my_style = ContainerStyle(;
    background_color=PRIMARY_LIGHT,
    border_color=BORDER,
    border_width=1.0f0,
    padding=25.0f0,
    corner_radius=25.0f0
)

my_style2 = ContainerStyle(;
    background_color=DANGER,
    border_color=BORDER,
    border_width=5.0f0,
    corner_radius=25.0f0
)

function MyApp()
    BaseContainer(
        BaseContainer(
            BaseContainer(; style=my_style2);
            style=my_style
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "container_style.svg", 812, 300);
nothing #hide
```

![Container Style](container_style.svg)

### Corner Radius

```@example ContainerExample
function MyApp()
    BaseContainer(
        IntrinsicRow([
            BaseContainer(; style=demo_card(corner_radius=0.0f0)),
            BaseContainer(; style=demo_card(corner_radius=15.0f0)),
            BaseContainer(; style=demo_card(corner_radius=40.0f0))
        ], spacing=20.0f0),
        style=demo_page()
    )
end

screenshot(MyApp, "container_corner_radius.svg", 812, 180);
nothing #hide
```

![Corner Radius Example](container_corner_radius.svg)

### Border Width

```@example ContainerExample
function MyApp()
    BaseContainer(
        IntrinsicRow([
            BaseContainer(; style=demo_card(border_width=0.0f0)),
            BaseContainer(; style=demo_card(border_width=4.0f0)),
            BaseContainer(; style=demo_card(border_width=10.0f0))
        ], spacing=20.0f0),
        style=demo_page()
    )
end

screenshot(MyApp, "container_border_width.svg", 812, 180);
nothing #hide
```

![Border Width Example](container_border_width.svg)

## Interactive and Disabled States

`Containers` wraps `BaseContainer` and introduce interactive states (hover, pressed) and disabled states with custom styling:

```@example ContainerExample
const CONTAINER_STYLE = demo_button()

const CONTAINER_HOVER_STYLE = demo_button_hover()

const CONTAINER_PRESSED_STYLE = demo_button_pressed()

const CONTAINER_DISABLED_STYLE = demo_button_disabled()

# Text styles
const LIGHT_TEXT_STYLE = TextStyle(color=TEXT)
const DISABLED_TEXT_STYLE = demo_muted_text()

# Container interaction states
button1 = Ref(InteractionState())
button2 = Ref(InteractionState())

function MyApp()
    return Container(
        Container(
            IntrinsicColumn([
                # Interactive container
                Container(
                    Fugl.TextLabel("Interactive Container", style=LIGHT_TEXT_STYLE),
                    style=CONTAINER_STYLE,
                    hover_style=CONTAINER_HOVER_STYLE,
                    pressed_style=CONTAINER_PRESSED_STYLE,
                    on_mouse_down=() -> println("Lef mouse button pressed down!"),
                    on_mouse_up=() -> println("Lef mouse button released!"),
                    on_click=() -> println("Interactive container clicked!"),
                    interaction_state= button1[],
                    on_interaction_state_change=(new_state) -> button1[] = new_state
                ),

                # Disabled container
                Container(
                    Fugl.TextLabel("Disabled Container", style=DISABLED_TEXT_STYLE),
                    style=CONTAINER_STYLE,
                    hover_style=CONTAINER_HOVER_STYLE,
                    pressed_style=CONTAINER_PRESSED_STYLE,
                    disabled=true,
                    disabled_style=CONTAINER_DISABLED_STYLE,
                    on_click=() -> println("This won't print - container is disabled"),
                    interaction_state= button2[],
                    on_interaction_state_change=(new_state) -> button2[] = new_state
                )
            ], spacing=12.0f0),
            style=ContainerStyle(
                background_color=SURFACE,
                padding=20.0f0,
                corner_radius=8.0f0
            )
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "container_interaction.svg", 812, 340);
nothing #hide
```

![Interactive Container Example](container_interaction.svg)
