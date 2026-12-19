# 3D Plot

`Plot3` draws 3D elements

- surfaces
- point clouds
- lines
- arrows
- meshes
- globes

Its **axes** defines the plot type.

The plot support CAD-style pan/zoom/rotate.

Special plot types for spherical and cylyndrical coordinate systems are supported, with special zoom/scale behaviour.

## A surface

A matrix as relief, `z[x, y]`.

```@example Plot3
using Fugl
using Main.DocsPalette

xs = range(-3, 3, length=64)
ys = range(-3, 3, length=64)
z = Float32[sinc(sqrt(x^2 + y^2)) for x in xs, y in ys]

surface_state = Ref(Plot3State())

function MyApp()
    return Container(
        Plot3(
            [SurfaceElement(z; x_range=(-3, 3), y_range=(-3, 3))],
            demo_plot3_style(; x_label="x", y_label="y", z_label="sinc r"),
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

`BoxAxes(; equal_axes=true)` draws one unit the same length along every axis — what a scene or
arrows in one physical space need — and `BoxAxes(; x_limits=(0, 1))` fixes a range instead of
following the data.
