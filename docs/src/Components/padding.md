# Padding

``` @example PaddingExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Padding(TextButton("SomeText"; container_style=demo_button(), text_style=demo_text()), 20.0f0),
        style = demo_page(padding = 0.0f0)
    )
end

screenshot(MyApp, "padding.svg", 812, 300);
nothing #hide
```

![Row example](padding.svg)
