# Legend

``` @example LegendExample
using Fugl
using Fugl: LinePlotElement, ScatterPlotElement, SOLID, DASH, CIRCLE
using Main.DocsPalette

# Modal state for legend position
legend_modal_state = Ref(ModalState(
    offset_x=50.0f0,
    offset_y=50.0f0
))

# Plot state for zoom/pan interaction
plot_state = Ref(PlotState())

plot_style = PlotStyle(
    background_color=SURFACE,
    grid_color=BORDER,
    axis_color=TEXT,
    show_grid=true,
    x_label="Time (s)",
    y_label="Amplitude",
    show_x_label=true,
    show_y_label=true,
)

# Dark mode styles
modal_style = ModalStyle(
    background_color=with_alpha(BACKGROUND, 0)
)

legend_card_style = ContainerStyle(
    background_color=with_alpha(SURFACE, 0.95),
    border_color=BORDER,
    border_width=2.0f0,
    padding=12.0f0,
    corner_radius=8.0f0
)

plot_card_style = ContainerStyle(
    background_color=SURFACE,
    border_color=BORDER,
    border_width=1.5f0,
    padding=12.0f0,
    corner_radius=6.0f0
)

title_text_style = TextStyle(size_points=18, color=TEXT)
legend_text_style = TextStyle(size_points=12, color=TEXT)

function MyApp()
    # Generate sample data
    x_data = collect(0.0:0.1:10.0)
    y1_data = sin.(x_data)
    y2_data = cos.(x_data)
    y3_data = sin.(x_data .* 2) .* 0.5

    # Create plot elements with labels
    elements = [
        LinePlotElement(y1_data; x_data=x_data,
            color=PRIMARY_LIGHT,
            width=3.0f0,
            line_style=SOLID,
            label="Sine"
        ),
        LinePlotElement(y2_data; x_data=x_data,
            color=DANGER,
            width=2.5f0,
            line_style=DASH,
            label="Cosine"
        ),
        ScatterPlotElement(y3_data; x_data=x_data,
            fill_color=PRIMARY,
            border_color=PRIMARY,
            marker_size=6.0f0,
            border_width=1.5f0,
            marker_type=CIRCLE,
            label="Double Frequency"
        )
    ]

    # Wrap plot in modal with legend
    return Modal(
            # Background: The plot
            Card(
                "Plot with Draggable Legend",
                Plot(
                    elements,
                    plot_style,
                    plot_state[],
                    (new_state) -> plot_state[] = new_state
                ),
                style=plot_card_style,
                title_style=title_text_style
            ),
            # Modal child: The legend
            Container(
                Legend(elements, text_style=legend_text_style, spacing=8.0f0, item_height=24.0f0),
                style=legend_card_style
            ),
            child_width=200.0f0,
            child_height=120.0f0,
            state=legend_modal_state[],
            style=modal_style,
            on_state_change=(new_state) -> legend_modal_state[] = new_state,
            capture_clicks_outside=false
        )
end

screenshot(MyApp, "legend.svg", 1000, 740);
nothing #hide
```

![Legend](legend.svg)
