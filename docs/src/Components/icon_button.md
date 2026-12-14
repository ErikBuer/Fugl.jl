# IconButton

```@example IconButtonExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        IconButton("../assets/julia_logo.png",
            container_style=demo_button(),
            on_click=() -> println("Icon clicked")
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "iconButton.svg", 200, 150);
nothing #hide
```

![Icon Button](iconButton.svg)

## SVG icons

An `IconButton` draws any file `Image` reads, an SVG included. An SVG icon is rasterized at the
size it is drawn, so it stays sharp at any size and screen density: right for a toolbar.

```@example SvgIconButtonExample
using Fugl
using Main.DocsPalette

icon(name) = "../assets/icon_$name.svg"

tool_button(name) = FixedSize(
    IconButton(icon(name),
        container_style=demo_button(),
        hover_style=demo_button_hover(),
        pressed_style=demo_button_pressed(),
        on_click=() -> println("$name clicked")
    ),
    40, 40
)

function MyApp()
    Container(
        IntrinsicRow([tool_button(name) for name in ("play", "pause", "stop", "settings")], spacing=6.0),
        style=demo_page()
    )
end

screenshot(MyApp, "svgIconButtons.svg", 300, 100);
nothing #hide
```

![SVG Icon Buttons](svgIconButtons.svg)
