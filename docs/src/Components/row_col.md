# Row/Column

## Column

`Column` is a component for creating linear layout. Each child is given an equal part of the available height.

``` @example ColumnExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Column([
            Container(style=demo_card()),
            Container(style=demo_card()),
            Container(style=demo_card()),
        ]),
        style=demo_page()
    )
end

screenshot(MyApp, "column.svg", 812, 300);
nothing #hide
```

![Column example](column.svg)

## Row

`Row` is a component for creating linear layout. Each child is given an equal part of the available width.

Note how we have omitted the vector in the `Row` argument. Either way is fine.

``` @example RowExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        Row(
            Container(style=demo_card()),
            Container(style=demo_card()),
            Container(style=demo_card()),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "row.svg", 812, 300);
nothing #hide
```

![Row example](row.svg)

## IntrinsicColumn

The `IntrinsicColumn` component uses the children's intrinsic heights while distributing remaining space among flexible children.

``` @example IntrinsicColumnExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    Container(
        IntrinsicColumn(
            FixedSize(Container(Text("Clipping width", style=demo_text()), style=demo_card()), 900, 50),
            FixedSize(Container(style=demo_card()), 400, 50),
            FixedSize(Container(style=demo_card()), 200, 50),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "intrinsic_column.svg", 812, 300);
nothing #hide
```

![Intrinsic Column](intrinsic_column.svg)

## IntrinsicRow

The `IntrinsicRow` component uses the children's intrinsic width while distributing remaining space among flexible children.

``` @example IntrinsicColumnExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    Container(
        IntrinsicRow(
            FixedSize(Container(Text("Clipping Height", style=demo_text()), style=demo_card()), 150, 900),
            FixedSize(Container(style=demo_card()), 150, 400),
            FixedSize(Container(style=demo_card()), 150, 200),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "intrinsic_row.svg", 812, 300);
nothing #hide
```

![Intrinsic row](intrinsic_row.svg)
