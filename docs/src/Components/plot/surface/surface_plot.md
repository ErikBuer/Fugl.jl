# Surface Plot

A matrix as relief, `z[x, y]`.

The camera moves as in a CAD program, in both 3D plots:

| | mouse | trackpad |
|---|---|---|
| orbit, about the point under the press | left drag, or Shift + middle drag | Shift + two fingers |
| pan | middle drag | two fingers |
| zoom, about the cursor | wheel, or Ctrl/Cmd + wheel | pinch, or Ctrl/Cmd + two fingers |
| fit | double-click | double-click |

`fit_surface_view(state)` and `surface_standard_view(state, :top)` (`:front`, `:back`, `:left`,
`:right`, `:bottom`, `:iso`) give the same from code. Off macOS a trackpad's two-finger swipe cannot
be told from a wheel, so it zooms.

```@example SurfacePlot
using Fugl
using Main.DocsPalette

xs = range(-3, 3, length=64)
ys = range(-3, 3, length=64)
z = Float32[sinc(sqrt(x^2 + y^2)) for x in xs, y in ys]

surface_state = Ref(SurfaceState())

function MyApp()
    return Container(
        SurfacePlot(
            [SurfaceElement(z; x_range=(-3, 3), y_range=(-3, 3))],
            demo_surface_style(; x_label="x", y_label="y", z_label="sinc r"),
            surface_state[],
            (s) -> surface_state[] = s
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "surface_plot.svg", 812, 540);
nothing #hide
```

![Surface Plot](surface_plot.svg)
