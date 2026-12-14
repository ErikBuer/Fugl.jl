# Line Plot

``` @example PlotExample
using Fugl
using Fugl: Text, LinePlotElement, SOLID, DASH, DOT
using Main.DocsPalette

function MyApp()
    # Generate sample data for demonstration
    x_data = collect(0.0:0.1:10.0)
    y1_data = sin.(x_data)
    y2_data = cos.(x_data)
    y3_data = sin.(x_data .* 2) .* 0.5

    # Card style
    card_style = ContainerStyle(
        background_color=SURFACE,
        border_color=BORDER,
        border_width=1.5f0,
        padding=12.0f0,
        corner_radius=6.0f0,
        anti_aliasing_width=1.0f0
    )

    # Title style
    card_title_style = TextStyle(
        size_points=18,
        color=TEXT
    )

    # Create multiple plot elements with dark theme compatible colors
    elements = [
        LinePlotElement(y1_data; x_data=x_data,
            color=PRIMARY_LIGHT,
            width=3.0f0,
            line_style=SOLID,
            )
        LinePlotElement(y2_data; x_data=x_data,
            color=DANGER,
            width=2.5f0,
            line_style=DASH,
        )
        LinePlotElement(y3_data; x_data=x_data,
            color=PRIMARY,
            width=2.0f0,
            line_style=DOT,
        )
    ]

    Card(
        "Dark Theme Plot Example",
        Plot(
            elements,
            demo_plot_style(
                background_color=SURFACE,
                grid_color=BORDER,
                axis_color=TEXT,
                show_grid=true,
                x_label="Time (seconds)",
                y_label="Amplitude",
                show_x_label=true,
                show_y_label=true,
            )
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "linePlot.svg", 812, 400);
nothing #hide
```

![Line Plot](linePlot.svg)

## Fixed Axis Bounds Example

``` @example PlotExample
using Fugl: Text, LinePlotElement, SOLID
using Main.DocsPalette

function MyApp()
    # Generate sample data that extends beyond our desired view
    x_data = collect(-2.0:0.1:12.0)
    y_data = sin.(x_data) .* exp.(-x_data ./ 10)

    # Create plot element
    elements = [
        LinePlotElement(y_data; x_data=x_data,
            color=BORDER,
            width=2.5f0,
            line_style=SOLID,
        )
    ]

    Card(
        "Fixed Axis Bounds: X=[0,8], Y=[-0.8,1.0] (data extends beyond view)",
        Plot(
            elements,
            demo_plot_style(
                background_color=SURFACE,
                grid_color=BORDER,
                axis_color=TEXT,
                show_grid=true
            ),
            PlotState(
                # Only show x from 0 to 8, y from -0.8 to 1.0
                x_min=0.0f0,
                x_max=8.0f0,
                y_min=-0.8f0,
                y_max=1.0f0
            ),
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "fixedBoundsPlot.svg", 812, 400);
nothing #hide
```

![Fixed Bounds Plot](fixedBoundsPlot.svg)

## State Management Example

``` @example PlotExample
using Fugl: Text, TextButton, LinePlotElement, SOLID
using Main.DocsPalette

function MyApp()
    # Generate sample data
    x_data = collect(0.0:0.2:10.0)
    y_data = sin.(x_data)

    elements = AbstractPlotElement[
        LinePlotElement(y_data; x_data=x_data,
        color=DANGER,
        width=3.0f0,
        line_style=SOLID,
        )
    ]

    # Create simple plot state for zoom control with initial view bounds
    plot_state = Ref(PlotState())

    # Define plot style with initial view
    plot_style = demo_plot_style(
        background_color=SURFACE,
        grid_color=BORDER,
        axis_color=TEXT,
        show_grid=true
    )

    # Plot with user-managed state - elements and bounds from state
    Card(
        "State Management Example",
        Plot(
            elements,              # Elements define what to plot
            plot_style,            # Style defines visual appearance
            plot_state[],          # State contains bounds and zoom info
            (new_state) -> plot_state[] = new_state
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "stateManagementPlot.svg", 812, 500);
nothing #hide
```

![State Management Plot](stateManagementPlot.svg)
