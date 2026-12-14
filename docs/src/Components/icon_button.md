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
