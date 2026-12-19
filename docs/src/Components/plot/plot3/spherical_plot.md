# Spherical Plot

A value in every direction, drawn as a radius: a radiation pattern, `values[θ, φ]`. A
`SphericalPlot` is a [`Plot3`](plot3.md) with `SphericalAxes` — the polar plot's third dimension.

The camera moves as every 3D plot's does. The scale moves as a polar plot's: Ctrl/Cmd + scroll
moves the outer limit, Ctrl/Cmd + Shift + scroll the inner one (the value at the origin).

Any 3D element goes in beside the pattern. One given in `coords=:spherical` — (r, θ, φ) — has its
radius read on the plot's scale, so the peak below is marked at its gain.

```@example SphericalPlot
using Fugl
using Fugl: Point3f
using Main.DocsPalette

theta = range(0, π / 2, length=90)
phi = range(0, 2π, length=180)
# A horn-like beam over the upper half space [dBi]
gain(t, p) = max(12 + 10log10(cos(t)^(8 + 4cos(2p)) + 1e-9), -18)
values = Float32[gain(t, p) for t in theta, p in phi]

state = Ref(spherical_state(; elevation=0.4f0))

function MyApp()
    return Container(
        SphericalPlot(
            [
                PatternElement(values; theta_range=(0, π / 2)),
                Scatter3Element([Point3f(12, 0, 0)]; coords=:spherical, color=DANGER, marker_size=9),
            ],
            demo_spherical_style(; label="dBi"),
            state[],
            (s) -> state[] = s
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "spherical_plot.svg", 812, 540);
nothing #hide
```

![Spherical Plot](spherical_plot.svg)

A `PatternElement` is also at home in a box-axes scene, placed by a `frame` beside the model that
carries it; there it gives its own `r_min`, `r_max` and `size` (in the scene's units).
