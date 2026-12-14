# Text Annotation

Text anchored to a point of the data, offset in points.

```@example TextAnnotation
using Fugl
using Fugl: CIRCLE, Point2f
using Main.DocsPalette

x = Float32.(range(0, 2π, length=100))
y = sin.(x)

function MyApp()
    return Card("Text Annotation",
        Plot([
            LinePlotElement(y; x_data=x, color=PRIMARY_LIGHT),
            ScatterPlotElement(Float32[1]; x_data=Float32[π / 2], marker_type=CIRCLE, fill_color=SECONDARY, border_color=SECONDARY),
            PlotTextElement(π / 2, 1, "Peak"; anchor_x=:left, offset=Point2f(10, 0), color=TEXT),
        ], demo_plot_style()),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "text_annotation.svg", 812, 340);
nothing #hide
```

![Text Annotation](text_annotation.svg)
