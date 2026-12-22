# Outset

The opposite of `Padding`: the child draws past the space its parent gives it.

```@example Outset
using Fugl
using Main.DocsPalette

row(label) = Container(Fugl.TextLabel(label, style=demo_text()); style=demo_button(corner_radius=0.0f0))

function MyApp()
    return Container(
        IntrinsicHeight(Container(
            IntrinsicColumn([
                # Laid out inside the card's 16 points of padding
                IntrinsicHeight(row("Inside the padding")),
                # Reaches through that padding to the card's border
                IntrinsicHeight(Outset(row("Outset through the padding"); left=16, right=16)),
            ], spacing=10.0);
            style=demo_card(padding=16.0f0)
        )),
        style=demo_page()
    )
end

screenshot(MyApp, "outset.svg", 400, 160);
nothing #hide
```

![Outset](outset.svg)
