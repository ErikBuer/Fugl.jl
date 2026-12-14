# PlotStyle

The `PlotStyle` struct provides control over the visual appearance of plots.

## Overview

`PlotStyle` allows you to customize:

- Background and grid colors
- Individual axis line visibility (left, right, top, bottom)
- Tick mark visibility (x and y axes independently)
- Tick label visibility (x and y axes independently)
- Grid appearance
- Anti-aliasing settings

## Example: Granular Axis Control

This example demonstrates the flexibility of the granular axis control system:

``` @example AxisControlExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function axis_control_demo()
    # Create sample data
    x_data = Float32.(0:0.2:4π)
    y_data = Float32.(sin.(x_data))
    line_element = LinePlotElement(y_data, x_data=x_data, color=PRIMARY_LIGHT)
    plots = [
        # 1. Standard plot (left and bottom axes only)
        Plot([line_element], demo_plot_style(
            show_grid=false,
            show_left_axis=true,
            show_right_axis=false,
            show_top_axis=false,
            show_bottom_axis=true,
            show_x_tick_marks=true,
            show_y_tick_marks=true,
            show_x_tick_labels=true,
            show_y_tick_labels=true
        )),

        # 2. Box plot (all four axis lines)
        Plot([line_element], demo_plot_style(
            show_grid=false,
            show_left_axis=true,
            show_right_axis=true,
            show_top_axis=true,
            show_bottom_axis=true,
            show_x_tick_marks=true,
            show_y_tick_marks=true,
            show_x_tick_labels=true,
            show_y_tick_labels=true
        )),

        # 3. Only tick marks (no axis lines, no labels)
        Plot([line_element], demo_plot_style(
            show_grid=false,
            show_left_axis=false,
            show_right_axis=false,
            show_top_axis=false,
            show_bottom_axis=false,
            show_x_tick_marks=true,
            show_y_tick_marks=true,
            show_x_tick_labels=false,
            show_y_tick_labels=false
        )),

        # 4. Only tick labels (no axis lines, no tick marks)
        Plot([line_element], demo_plot_style(
            show_grid=false,
            show_left_axis=false,
            show_right_axis=false,
            show_top_axis=false,
            show_bottom_axis=false,
            show_x_tick_marks=false,
            show_y_tick_marks=false,
            show_x_tick_labels=true,
            show_y_tick_labels=true
        )),

        # 5. Only axis lines (no tick marks, no labels)
        Plot([line_element], demo_plot_style(
            show_grid=false,
            show_left_axis=true,
            show_right_axis=true,
            show_top_axis=true,
            show_bottom_axis=true,
            show_x_tick_marks=false,
            show_y_tick_marks=false,
            show_x_tick_labels=false,
            show_y_tick_labels=false
        )),

        # 6. Clean plot (nothing)
        Plot([line_element], demo_plot_style(
            show_grid=false,
            show_left_axis=false,
            show_right_axis=false,
            show_top_axis=false,
            show_bottom_axis=false,
            show_x_tick_marks=false,
            show_y_tick_marks=false,
            show_x_tick_labels=false,
            show_y_tick_labels=false
        ))
    ]

    labels = [
        "Standard (L+B)",
        "Box (All axis lines)",
        "Only tick marks",
        "Only tick labels",
        "Only axis lines",
        "Clean plot"
    ]

    # Create rows of plots
    rows = AbstractView[]
    for i in 1:2
        row_plots = AbstractView[]
        for j in 1:3
            idx = (i - 1) * 3 + j
            if idx <= length(plots)
                push!(row_plots, IntrinsicColumn([
                        IntrinsicHeight(Text(labels[idx], style=demo_text(size_points=14))),
                        plots[idx]
                    ], spacing=0.0))
            end
        end
        push!(rows, Row(row_plots, spacing=0.0))
    end

    ui = Card("Granular Axis Control Examples",
        Column(rows, spacing=0.0),
        style=demo_card(),
        title_style=demo_title()
    )

    return ui
end

# Run the demo
screenshot(axis_control_demo, "AxisControlDemo.svg", 812, 812);
nothing #hide
```

![Axis Control](AxisControlDemo.svg)

## Tick formats: axes read in units of a constant

Tick positions and tick labels both come from an axis's *tick format*. The default,
`NumericTickFormat`, is the decimal grid every plot above uses. `UnitTickFormat` places ticks on
fractions of a constant and labels them with that constant's symbol, which is what an axis in
radians wants: `PiTicks()` gives `-π, -π/2, 0, π/2, π` where a decimal grid would give
`-3, -2, -1, 0, 1, 2, 3` and never land on π at all.

The format is per axis — `x_tick_format` and `y_tick_format` — and nothing else changes: the data
is still in its own coordinates, so an element plotted against a π-labelled axis needs to know
nothing about it.

``` @example TickFormatExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function tick_format_demo()
    x_data = Float32.(-π:0.05:π)
    line_element = LinePlotElement(Float32.(sin.(x_data)), x_data=x_data,
        color=PRIMARY_LIGHT)

    decimal_plot = Plot([line_element], demo_plot_style(
        x_label="ῶ [rad/sample]", show_x_label=true
    ))

    pi_plot = Plot([line_element], demo_plot_style(
        x_tick_format=PiTicks(),
        x_label="ῶ [rad/sample]", show_x_label=true
    ))

    return Container(
        IntrinsicColumn([
            IntrinsicHeight(Text("Default (decimal) vs PiTicks()", style=demo_text(size_points=20))),
            Row([
                IntrinsicColumn([
                    IntrinsicHeight(Text("NumericTickFormat", style=demo_text(size_points=14))),
                    decimal_plot
                ], spacing=0.0),
                IntrinsicColumn([
                    IntrinsicHeight(Text("PiTicks()", style=demo_text(size_points=14))),
                    pi_plot
                ], spacing=0.0)
            ], spacing=0.0)
        ], spacing=0.0),
        style=demo_page()
    )
end

screenshot(tick_format_demo, "TickFormatDemo.svg", 812, 420);
nothing #hide
```

![Tick Formats](TickFormatDemo.svg)

Any unit works — `UnitTickFormat(unit, symbol)` takes the unit in data coordinates and an atomic
symbol to write it with, and `TurnTicks()` is the ready-made one for an axis read in whole turns
(`τ`). A tick that is no simple fraction of the unit is written as a decimal multiple (`0.37π`), and
a unit axis is written all one way: the moment one tick needs decimals, every tick on that axis gets
them.

Surfaces take the same formats, one per axis: `SurfaceStyle(x_tick_format=…, y_tick_format=…,
z_tick_format=…)`.
