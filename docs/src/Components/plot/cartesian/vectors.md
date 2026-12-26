# Vectors

Arrows from `origins`, each reaching its vector in data coordinates: a flow, a gradient, a field.

```@example Vectors
using Fugl
using Fugl: Point2f
using Main.DocsPalette

origins = [Point2f(x, y) for x in -2:0.4:2 for y in -2:0.4:2]
swirl = [Point2f(-p[2], p[1]) for p in origins]
field = VectorPlotElement(origins, swirl; scale=0.15, color_by_magnitude=true)

tails = [Point2f(0, 0), Point2f(3, 1), Point2f(0, 0)]
steps = [Point2f(3, 1), Point2f(-1, 2), Point2f(2, 3)]
terms = VectorPlotElement(tails[1:2], steps[1:2]; color=PRIMARY, width=2, head_size=12)
total = VectorPlotElement(tails[3:3], steps[3:3]; color=SECONDARY, width=2, head_size=12, line_style=DASH)

vector_card(title, elements) = Card(title, Plot(elements, demo_plot_style()), style=demo_card(), title_style=demo_title())

function MyApp()
    return Row([
        vector_card("Field", [field]),
        vector_card("Vector sum", [terms, total]),
    ])
end

screenshot(MyApp, "vectors.png", 900, 440);
nothing #hide
```

![Vectors](vectors.png)
