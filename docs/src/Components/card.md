# Card

The `Card` component displays a title and content in a styled container, useful for quickly get a UI up an running.

## Example

```@example Card
using Fugl
using Main.DocsPalette

function MyApp()
    Card(
        "Card Title",
        Fugl.Text("Card contents", style=demo_text()),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "card_example.svg", 812, 300);
nothing #hide
```

![Card Example](card_example.svg)
