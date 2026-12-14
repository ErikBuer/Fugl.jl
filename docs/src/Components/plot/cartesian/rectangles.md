# Rectangles

Filled boxes in data space, each its own color.

```@example Rectangles
using Fugl
using Main.DocsPalette

x_min = Float32[0, 2, 3, 5, 6.5]
x_max = Float32[1.5, 3, 5, 6, 8]
y_min = Float32[60, 64, 62, 67, 60]
y_max = y_min .+ 1
colors = [PRIMARY_LIGHT, SECONDARY, PRIMARY_LIGHT, DANGER, SECONDARY]

function MyApp()
    return Card("Rectangles in Plot",
        Plot([RectanglesPlotElement(x_min, x_max, y_min, y_max, colors)], demo_plot_style()),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "rectangles.svg", 812, 340);
nothing #hide
```

![Rectangles](rectangles.svg)
