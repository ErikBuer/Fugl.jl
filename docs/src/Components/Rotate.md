# Rotate

The `Rotate` component applies rotation transformations to any child component.

```@example rotate_basic
using Fugl # hide
using Main.DocsPalette

function MyApp()
        Container(
            Padding(Row([
                    TextLabel("Normal Text", style=demo_text()),
                    Rotate(TextLabel("90° Rotated Text", style=demo_text()), rotation_degrees=90.0f0),
                    Rotate(TextLabel("45° Rotated Text", style=demo_text()), rotation_degrees=45.0f0),
                    Rotate(
                        Container(
                            Column([
                                TextLabel("Multi-line", style=demo_text()),
                                TextLabel("Rotated Container", style=demo_text())
                            ]),
                            style=demo_card(padding=10.0f0)
                        ),
                        rotation_degrees=30.0f0
                    )
                ], spacing=30.0), 20.0f0),
            style=demo_page()
        )
    end

screenshot(MyApp, "basic_rotation.svg", 812, 400)
nothing # hide
```

![Basic rotation](basic_rotation.svg)
