# Outset

The opposite of `Padding`: the child draws past the space its parent gives it.

```@example Outset
using Fugl
using Main.DocsPalette

band = Container(Fugl.Text("Reaches the edges", style=demo_text()); style=demo_button(corner_radius=0.0f0))

function MyApp()
    return Container(
        Container(
            IntrinsicColumn([
                IntrinsicHeight(Fugl.Text("Inside the padding", style=demo_text())),
                IntrinsicHeight(Outset(band; left=10, right=10)),
            ]);
            style=demo_card(padding=10.0f0, corner_radius=0.0f0)
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "outset.svg", 400, 160);
nothing #hide
```

![Outset](outset.svg)
