# Scatter Plot

``` @example ScatterPlotExample
using Fugl
using Fugl: Text, ScatterPlotElement, CIRCLE, TRIANGLE, RECTANGLE
using Main.DocsPalette

function MyApp()
    # Generate sample data for scatter plot
    x_data = collect(1:10)
    y1_data = rand(10) .* 5 .+ 2  # Random data between 2-7
    y2_data = rand(10) .* 3 .+ 4  # Random data between 4-7
    y3_data = rand(10) .* 4 .+ 1  # Random data between 1-5

    # Create scatter plot elements with different marker types
    elements = [
        ScatterPlotElement(y1_data; x_data=x_data,
                          fill_color=with_alpha(PRIMARY_LIGHT, 0.8),
                          border_color=PRIMARY_LIGHT,
                          marker_size=8.0f0,
                          border_width=2.0f0,
                          marker_type=CIRCLE,
        )
        ScatterPlotElement(y2_data; x_data=x_data,
                          fill_color=with_alpha(SECONDARY, 0.8),
                          border_color=SECONDARY,
                          marker_size=8.0f0,
                          border_width=2.0f0,
                          marker_type=TRIANGLE,
        )
        ScatterPlotElement(y3_data; x_data=x_data,
                          fill_color=with_alpha(DANGER, 0.8),
                          border_color=DANGER,
                          marker_size=8.0f0,
                          border_width=2.0f0,
                          marker_type=RECTANGLE,
        )
    ]

    Card(
        "Scatter Plot Example",
        Plot(
            elements,
            demo_plot_style(
                show_grid=true,
                anti_aliasing_width=1.5f0
            )
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "scatterPlot.svg", 812, 400);
nothing #hide
```

![Scatter Plot](scatterPlot.svg)
