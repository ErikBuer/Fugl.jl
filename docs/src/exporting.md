# Exporting

Any view can be written as SVG or PDF. The vector output is the same render pass the window draws.

```@example Exporting
using Fugl
using Main.DocsPalette

x = Float32.(range(0, 4π, length=200))

function Figure()
    Plot([LinePlotElement(sin.(x); x_data=x, color=PRIMARY_LIGHT)], demo_plot_style())
end

save_svg("figure.svg", Figure; width=600.0f0, height=300.0f0)
save_pdf("figure.pdf", Figure; width=600.0f0, height=300.0f0)
nothing #hide
```

![Exported figure](figure.svg)

`render_svg` and `render_pdf` return the document instead of writing it. `render_png` rasterizes a view on the running app's OpenGL context, for copying a picture from inside a frame.
