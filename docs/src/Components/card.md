# Card

The `Card` component displays a title and content in a styled container, useful for quickly get a UI up an running.

## Example

```@example Card
using Fugl
using Main.DocsPalette

function MyApp()
    Card(
        "Card Title",
        Fugl.TextLabel("Card contents", style=demo_text()),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "card_example.svg", 812, 300);
nothing #hide
```

![Card Example](card_example.svg)

## Any View as Title

```@example CardViewTitle
using Fugl
using Main.DocsPalette

function MyApp()
    Card(
        MathLabel(raw"Gain $|H(j\omega)|^2 = 1 / (1 + (\omega/\omega_c)^{2n})$"; style=demo_title(), horizontal_align=:left),
        Fugl.TextLabel("A title is a string or any view: here a label with a formula.", style=demo_text()),
        style=demo_card()
    )
end

screenshot(MyApp, "card_view_title.svg", 812, 300);
nothing #hide
```

![Card with a formula title](card_view_title.svg)
