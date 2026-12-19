# Pattern Plot

A value in every direction, drawn as a radius: a radiation pattern. `values[θ, φ]`.

The camera moves as a [Surface Plot](surface_plot.md)'s does. The scale moves as a polar plot's:
Ctrl/Cmd + scroll moves the outer limit, Shift + wheel or Alt/Option + scroll the inner one.

```@example PatternPlot
using Fugl
using Main.DocsPalette

theta = range(0, π / 2, length=90)
phi = range(0, 2π, length=180)
# A horn-like beam over the upper half space [dBi]
gain(t, p) = max(12 + 10log10(cos(t)^(8 + 4cos(2p)) + 1e-9), -18)
values = Float32[gain(t, p) for t in theta, p in phi]

state = Ref(PatternState(; elevation=0.4f0))

function MyApp()
    return Container(
        PatternPlot(
            [PatternElement(values; theta_range=(0, π / 2))],
            demo_pattern_style(; label="dBi"),
            state[],
            (s) -> state[] = s
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "pattern_plot.svg", 812, 540);
nothing #hide
```

![Pattern Plot](pattern_plot.svg)
