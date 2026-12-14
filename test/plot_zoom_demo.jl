using Fugl
using Fugl: Text, TextButton, ScatterPlotElement, CIRCLE, TRIANGLE, RECTANGLE

function plot_zoom_demo()
    # Create plot data
    time_data = collect(0.0:0.1:10.0)
    y_data = sin.(time_data)

    # Create stem plot data with 256 points
    stem_x = collect(0.0:0.04:10.24)  # 256 points from 0 to ~10.24
    stem_y = 0.5 * sin.(stem_x * 2) .* exp.(-stem_x * 0.1)  # Damped sine wave

    # Traces with missing data. NaN marks a sample that does not exist; the line must break
    # there rather than bridging the gap or dropping the trace.
    #
    # Two of them, because gaps take different routes through the renderer. The short one stays
    # on the exact path (its points go to the GPU verbatim). The long one is past the decimation
    # threshold, so it is reduced to min/max per pixel column before upload — the gaps have to
    # survive that reduction, including one narrower than a single column.
    gap_x = collect(0.0:0.05:10.0)
    gap_y = 0.6 .* cos.(gap_x .* 1.5) .+ 0.15
    gap_y[60:80] .= NaN          # a run of missing samples
    gap_y[130] = NaN             # a single missing sample

    # A dashed curve. Dash phase is arc length in screen space, so the cadence stays even where
    # the curve is steep — and it is recomputed only when the view's scale changes, never on a pan.
    dash_x = collect(0.0:0.02:10.0)
    dash_y = 0.45 .* sin.(dash_x .* 0.8) .+ 0.45

    long_n = 50_000
    long_x = collect(range(0.0, 10.0, length=long_n))
    long_y = 0.35 .* sin.(range(0, 30π, length=long_n)) .- 0.55
    long_y[12_000:18_000] .= NaN     # wide gap, many pixel columns
    long_y[33_000:33_002] .= NaN     # gap narrower than one pixel column

    # Create scatter plot data
    scatter_x = collect(1.0:1.0:10.0)
    scatter_y1 = rand(10) .* 0.8 .+ 0.1   # Random data between 0.1-0.9
    scatter_y2 = rand(10) .* 0.6 .- 0.5   # Random data between -0.5-0.1
    scatter_y3 = rand(10) .* 0.4 .- 0.8   # Random data between -0.8--0.4

    # Create plot elements
    elements = AbstractPlotElement[
        LinePlotElement(
            y_data;
            x_data=time_data,
            color=Vec4{Float32}(0.0, 0.8, 0.2, 1.0),  # Green
            width=3.0f0,
            line_style=SOLID,
            label="Sine Wave"
        ),
        LinePlotElement(
            gap_y;
            x_data=gap_x,
            color=Vec4{Float32}(0.2, 0.85, 0.9, 1.0),  # Cyan
            width=2.5f0,
            line_style=SOLID,
            label="Missing Data (201 pts)"
        ),
        LinePlotElement(
            long_y;
            x_data=long_x,
            color=Vec4{Float32}(0.95, 0.85, 0.2, 1.0),  # Yellow
            width=2.0f0,
            line_style=SOLID,
            label="Missing Data (50k pts, decimated)"
        ),
        LinePlotElement(
            dash_y;
            x_data=dash_x,
            color=Vec4{Float32}(0.85, 0.45, 0.95, 1.0),  # Violet
            width=2.5f0,
            line_style=DASH,
            label="Dashed Curve"
        ),
        StemPlotElement(
            stem_y;
            x_data=stem_x,
            line_color=Vec4{Float32}(0.8, 0.2, 0.0, 1.0),    # Red stems
            fill_color=Vec4{Float32}(0.8, 0.4, 0.0, 1.0),    # Orange markers
            border_color=Vec4{Float32}(0.4, 0.1, 0.0, 1.0),  # Dark red border
            line_width=1.5f0,
            marker_size=3.0f0,
            border_width=0.5f0,
            marker_type=CIRCLE,
            baseline=0.0f0,
            label="Damped Sine (256 pts)"
        ),
        ScatterPlotElement(
            scatter_y1;
            x_data=scatter_x,
            fill_color=Vec4{Float32}(0.2, 0.6, 0.8, 0.8),    # Blue
            border_color=Vec4{Float32}(0.1, 0.3, 0.4, 1.0),
            marker_size=8.0f0,
            border_width=4f0,
            marker_type=CIRCLE,
            label="Scatter Circles"
        ),
        ScatterPlotElement(
            scatter_y2;
            x_data=scatter_x,
            fill_color=Vec4{Float32}(0.8, 0.6, 0.2, 0.8),    # Orange
            border_color=Vec4{Float32}(0.4, 0.3, 0.1, 1.0),
            marker_size=7.0f0,
            border_width=1.5f0,
            marker_type=TRIANGLE,
            label="Scatter Triangles"
        ),
        ScatterPlotElement(
            scatter_y3;
            x_data=scatter_x,
            fill_color=Vec4{Float32}(0.8, 0.2, 0.6, 0.8),    # Magenta
            border_color=Vec4{Float32}(0.4, 0.1, 0.3, 1.0),
            marker_size=8.0f0,
            border_width=1.5f0,
            marker_type=RECTANGLE,
            label="Scatter Rectangles"
        )
    ]

    # Create plot state for zoom control
    plot_state = Ref(PlotState(y_min=-0.2f0))

    # Interaction state for the reset button (required for click detection)
    reset_button_state = Ref(InteractionState())

    # Define plot style (visual appearance only)
    plot_style = PlotStyle(
        background_color=Vec4{Float32}(0.12f0, 0.12f0, 0.14f0, 1.0f0),  # Dark background
        grid_color=Vec4{Float32}(0.35f0, 0.35f0, 0.4f0, 1.0f0),         # Muted grid
        axis_color=Vec4{Float32}(0.9f0, 0.9f0, 0.9f0, 1.0f0),           # Light axes and labels
        label_size_points=16f0,
        show_grid=true,
        show_legend=true,
        x_label="Time (seconds)",
        y_label="Amplitude",
        show_x_label=true,
        show_y_label=true,
    )

    function MyApp()
        Card(
            "Plot Zoom Demo",
            IntrinsicColumn([
                    # Plot with user-managed state

                    Plot(
                        elements,               # Elements are passed directly
                        plot_style,             # Style for visual appearance
                        plot_state[],           # State only contains bounds and zoom
                        (new_state) -> plot_state[] = new_state
                    ),

                    # Simple reset button
                    IntrinsicHeight(
                        TextButton(
                            "Reset View";
                            interaction_state=reset_button_state[],
                            on_interaction_state_change=(new_state) -> reset_button_state[] = new_state,
                            on_click=() -> begin
                                plot_state[] = PlotState()  # Reset to auto-scale
                            end,
                            container_style=ContainerStyle(
                                background_color=Vec4{Float32}(0.2f0, 0.2f0, 0.25f0, 1.0f0),
                                border_color=Vec4{Float32}(0.4f0, 0.4f0, 0.45f0, 1.0f0),
                                border_width=1.5f0,
                                padding=5.0f0
                            ),
                            text_style=TextStyle(
                                color=Vec4{Float32}(0.9f0, 0.9f0, 0.9f0, 1.0f0)
                            )
                        )
                    )
                ], spacing=0.0
            ),
            style=ContainerStyle(
                background_color=Vec4{Float32}(0.15f0, 0.15f0, 0.18f0, 1.0f0),
                border_color=Vec4{Float32}(0.3f0, 0.3f0, 0.35f0, 1.0f0),
                border_width=1.5f0,
                padding=0.0f0
            ),
            title_style=TextStyle(
                color=Vec4{Float32}(0.9f0, 0.9f0, 0.9f0, 1.0f0)
            )
        )
    end

    Fugl.run(MyApp, title="Plot Zoom Demo", window_width_points=812, window_height_points=600, fps_overlay=true)
end

plot_zoom_demo()
