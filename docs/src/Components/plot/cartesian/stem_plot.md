# Stem Plot

``` @example StemPlotExample
using Fugl
using Fugl: Text, StemPlotElement, CIRCLE, TRIANGLE
using Main.DocsPalette

function MyApp()
    # Generate sample data for stem plot
    x_data = collect(1:8)
    y1_data = [3.2, 5.1, 2.8, 6.3, 4.7, 3.9, 5.5, 4.2]
    y2_data = [2.1, 3.8, 4.2, 2.9, 5.4, 4.1, 3.6, 4.8]

    # Create stem plot elements
    elements = [
        StemPlotElement(y1_data; x_data=x_data,
                       line_width=3.0f0,
                       marker_size=6.0f0,
                       border_width=1.5f0,
                       marker_type=CIRCLE,
                       baseline=0.0f0,
        )
        StemPlotElement(y2_data; x_data=x_data .+ 0.3,  # Offset x slightly for visibility
                       line_color=PRIMARY,
                       fill_color=PRIMARY,
                       border_color=PRIMARY,
                       line_width=3.0f0,
                       marker_size=6.0f0,
                       border_width=1.5f0,
                       marker_type=TRIANGLE,
                       baseline=0.0f0,
        )
    ]

    Card(
        "Stem Plot Example",
        Plot(
            elements,
            demo_plot_style(
                background_color=SURFACE,
                grid_color=BORDER,
                axis_color=TEXT,
                show_grid=true,
                anti_aliasing_width=1.5f0
            )
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "stemPlot.svg", 812, 400);
nothing #hide
```

![Stem Plot](stemPlot.svg)
