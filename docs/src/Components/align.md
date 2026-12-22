# Align

The alignment components allow you to position sized components within their containers.

## Horizontal Alignment

``` @example AlignHorizontalExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Column(
            AlignHorizontal(FixedSize(Container(TextLabel("Left", style=demo_text()), style=demo_card()), 100, 50), :left),
            AlignHorizontal(FixedSize(Container(TextLabel("Center", style=demo_text()), style=demo_card()), 100, 50), :center),
            AlignHorizontal(FixedSize(Container(TextLabel("Right", style=demo_text()), style=demo_card()), 100, 50), :right),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "horizontal_alignment.svg", 812, 300);
nothing #hide
```

![Horizontal alignment example](horizontal_alignment.svg)

## Vertical Alignment

``` @example AlignVerticalExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Row(
            AlignVertical(IntrinsicSize(Container(TextLabel("Top", style=demo_text()), style=demo_card())), :top),
            AlignVertical(IntrinsicSize(Container(TextLabel("Middle", style=demo_text()), style=demo_card())), :middle),
            AlignVertical(IntrinsicSize(Container(TextLabel("Bottom", style=demo_text()), style=demo_card())), :bottom),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "vertical_alignment.svg", 812, 300);
nothing #hide
```

![Vertical alignment example](vertical_alignment.svg)

## Convenience Functions

For shorter code, you can use these convenience functions:

``` @example AlignConvenienceExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Column(
            # Horizontal alignment shortcuts
            AlignLeft(FixedSize(Container(TextLabel("Left", style=demo_text()), style=demo_card()), 100, 30)),
            AlignCenter(FixedSize(Container(TextLabel("Center", style=demo_text()), style=demo_card()), 100, 30)),
            AlignRight(FixedSize(Container(TextLabel("Right", style=demo_text()), style=demo_card()), 100, 30)),
            # Vertical alignment shortcuts
            Row(
                AlignTop(IntrinsicSize(Container(TextLabel("Top", style=demo_text()), style=demo_card()))),
                AlignMiddle(IntrinsicSize(Container(TextLabel("Middle", style=demo_text()), style=demo_card()))),
                AlignBottom(IntrinsicSize(Container(TextLabel("Bottom", style=demo_text()), style=demo_card()))),
            )
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "alignment_convenience.svg", 812, 400);
nothing #hide
```

![Alignment convenience functions](alignment_convenience.svg)
