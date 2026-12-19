# Cylindrical Plot

A polar plot extruded along z: a value drawn as a distance from the z axis against azimuth, with z an
ordinary linear axis — polar cuts stacked over frequency, time or elevation. A `CylindricalPlot` is
a [`Plot3`](plot3.md) with `CylindricalAxes`.

Give the cuts in `coords=:cylindrical` — (ρ, φ, z), with ρ the value: it is read on the radial
scale, `r_min` on the axis and `r_max` on the wall. The scale moves as a polar plot's: Ctrl/Cmd +
scroll moves the outer limit, Ctrl/Cmd + Shift + scroll the inner one (the value on the axis).

```@example CylindricalPlot
using Fugl
using Fugl: Point3f
using Main.DocsPalette

phi = range(0, 2π, length=181)
# A beam that narrows as the frequency rises [dB]
cut(f) = Line3Element([Point3f(max(10log10(cos(p / 2)^(2f) + 1e-9), -30), p, f) for p in phi];
    coords=:cylindrical, width=2.0, color=PRIMARY_LIGHT)

state = Ref(cylindrical_state(; r_min=-30, r_max=0, auto_scale=false, elevation=0.5f0))

function MyApp()
    return Container(
        CylindricalPlot(
            [cut(f) for f in 1:6],
            demo_cylindrical_style(; label="dB", z_label="GHz"),
            state[],
            (s) -> state[] = s
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "cylindrical_plot.svg", 812, 540);
nothing #hide
```

![Cylindrical Plot](cylindrical_plot.svg)
