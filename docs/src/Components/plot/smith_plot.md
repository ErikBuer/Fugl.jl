# Smith Plot

``` @example SmithPlotExample
using Fugl
using Main.DocsPalette

# Build a sample load sweep in normalized impedance z = r + jx.
r_data = Float32[0.2, 0.35, 0.5, 0.8, 1.0, 1.4, 2.1, 3.0]
x_data = Float32[-1.8, -1.2, -0.8, -0.3, 0.0, 0.4, 0.9, 1.4]

trace1 = SmithTraceFromNormalizedImpedance(
    r_data,
    x_data;
    label="Z sweep",
    color=PRIMARY_LIGHT,
    width=2.6f0,
    show_markers=true,
    marker_size=5.5f0
)

# Example admittance trajectory.
g_data = Float32[0.1, 0.2, 0.35, 0.5, 0.8, 1.2, 1.6]
b_data = Float32[1.8, 1.2, 0.8, 0.3, -0.2, -0.8, -1.2]
trace2 = SmithTraceFromNormalizedAdmittance(
    g_data,
    b_data;
    label="Y sweep",
    color=SECONDARY,
    width=2.0f0,
    show_markers=false
)

smith_style = demo_smith_style(show_admittance_grid=false)

function MyApp()
    Card(
        "Smith Plot Demo",
        SmithPlot([trace1, trace2], smith_style),
        style=demo_card(padding=10.0f0),
        title_style=demo_title()
    )
end

screenshot(MyApp, "smithPlot.svg", 920, 860)
nothing #hide
```

![Smith Plot](smithPlot.svg)
