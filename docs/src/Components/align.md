# Align

The alignment components allow you to position sized components within their containers.

## Horizontal Alignment

``` @example AlignHorizontalExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    Container(
        Column(
            AlignHorizontal(FixedSize(Container(Text("Left", style=demo_text()), style=demo_card()), 100, 50), :left),
            AlignHorizontal(FixedSize(Container(Text("Center", style=demo_text()), style=demo_card()), 100, 50), :center),
            AlignHorizontal(FixedSize(Container(Text("Right", style=demo_text()), style=demo_card()), 100, 50), :right),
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
using Fugl: Text
using Main.DocsPalette

function MyApp()
    Container(
        Row(
            AlignVertical(IntrinsicSize(Container(Text("Top", style=demo_text()), style=demo_card())), :top),
            AlignVertical(IntrinsicSize(Container(Text("Middle", style=demo_text()), style=demo_card())), :middle),
            AlignVertical(IntrinsicSize(Container(Text("Bottom", style=demo_text()), style=demo_card())), :bottom),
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
using Fugl: Text
using Main.DocsPalette

function MyApp()
    Container(
        Column(
            # Horizontal alignment shortcuts
            AlignLeft(FixedSize(Container(Text("Left", style=demo_text()), style=demo_card()), 100, 30)),
            AlignCenter(FixedSize(Container(Text("Center", style=demo_text()), style=demo_card()), 100, 30)),
            AlignRight(FixedSize(Container(Text("Right", style=demo_text()), style=demo_card()), 100, 30)),
            # Vertical alignment shortcuts
            Row(
                AlignTop(IntrinsicSize(Container(Text("Top", style=demo_text()), style=demo_card()))),
                AlignMiddle(IntrinsicSize(Container(Text("Middle", style=demo_text()), style=demo_card()))),
                AlignBottom(IntrinsicSize(Container(Text("Bottom", style=demo_text()), style=demo_card()))),
            )
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "alignment_convenience.svg", 812, 400);
nothing #hide
```

![Alignment convenience functions](alignment_convenience.svg)
