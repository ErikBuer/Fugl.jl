# Sizing

``` @example IntrinsicSizeExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Column(
            IntrinsicWidth(Container(TextLabel("IntrinsicWidth", style=demo_text()), style=demo_card())),
            IntrinsicSize(Container(TextLabel("IntrinsicSize", style=demo_text()), style=demo_card())),
            IntrinsicHeight(Container(TextLabel("IntrinsicHeight", style=demo_text()), style=demo_card())),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "intrinsic_sizing.svg", 812, 300);
nothing #hide
```

![Intrinsic sizing example](intrinsic_sizing.svg)

``` @example FixedSizeExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Column(
            FixedSize(Container(style=demo_card()), 812, 50),
            FixedSize(Container(style=demo_card()), 812, 50),
            FixedSize(Container(style=demo_card()), 812, 50),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "fixed_sizing.svg", 812, 300);
nothing #hide
```

![Fixed sizing example](fixed_sizing.svg)

## Flexible Sizing

The flexible sizing components force their wrapped components to consume all available space from their parent, regardless of the child's intrinsic size preferences. These are useful when you want a component to fill remaining space in layouts.

``` @example FlexibleSizeExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Row(
            # IntrinsicWidth only takes what it needs
            IntrinsicWidth(Container(TextLabel("Intrinsic", style=demo_text()), style=demo_card())),
            # FlexibleWidth consumes all remaining space
            FlexibleWidth(Container(TextLabel("Flexible fills remaining space", style=demo_text()), style=demo_card())),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "flexible_width_comparison.svg", 812, 100);
nothing #hide
```

![Flexible width comparison](flexible_width_comparison.svg)

``` @example FlexibleHeightExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Column(
            # IntrinsicHeight only takes what it needs
            IntrinsicHeight(Container(TextLabel("Intrinsic", style=demo_text()), style=demo_card())),
            # FlexibleHeight consumes all remaining space
            FlexibleHeight(Container(TextLabel("Flexible\nfills\nremaining\nspace", style=demo_text()), style=demo_card())),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "flexible_height_comparison.svg", 812, 300);
nothing #hide
```

![Flexible height comparison](flexible_height_comparison.svg)

``` @example FlexibleSizeExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Column(
            TextLabel("FlexibleSize fills all available space:", style=demo_text()),
            FlexibleSize(Container(TextLabel("Flexible Size", style=demo_text()), style=demo_card())),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "flexible_size.svg", 812, 300);  
nothing #hide
```

![Flexible size example](flexible_size.svg)

## Weights

Flexible children share the leftover space equally by default. `weight` changes the split, in
proportion: a child weighted `0.25` next to one weighted `1.0` takes a fifth of the space, at
*every* size of the parent.

Reach for this instead of `FixedWidth` whenever the parent's pixel size is not fixed — a panel
inside a resizable window, or anything drawn at a zoom level. A fixed 90 px sidebar is a tenth of
a wide container and half of a narrow one, so the division appears to move as the container
resizes; a weight does not.

``` @example FlexibleWeightExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Row(
            FlexibleWidth(Container(TextLabel("weight 1.0", style=demo_text()), style=demo_card())),
            FlexibleWidth(Container(TextLabel("0.25", style=demo_text()), style=demo_card()); weight=0.25),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "flexible_weight.svg", 812, 100);
nothing #hide
```

![Flexible weight example](flexible_weight.svg)
