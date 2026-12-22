# Separator Lines

Separator lines are visual elements used to divide content in your UI.

## HLine

Horizontal line separator that fills the available width.

```@example VlineHline
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        IntrinsicColumn([
            IntrinsicHeight(Fugl.TextLabel("Default Line", style=demo_text())),
            HLine(style=demo_separator()),  # Basic horizontal line
            IntrinsicHeight(Fugl.TextLabel("Oversize Line", style=demo_text())),
            HLine(style=demo_separator(line_width=3.0f0, color=DANGER), end_length=6.0f0),
        ],
        spacing=10.0f0),
        style=demo_page()
    )
end

screenshot(MyApp, "hline_example.svg", 812, 300);
nothing #hide
```

![HLine Example](hline_example.svg)

## VLine

Vertical line separator that fills the available height.

```@example VlineHline
function MyApp()
    Container(
        IntrinsicRow([
            Container(Fugl.TextLabel("Undersized Line", style=demo_text()), style=demo_card()),
            VLine(style=demo_separator(), end_length=-10.0f0),  # Basic vertical line
            Container(Fugl.TextLabel("Styled Line", style=demo_text()), style=demo_card()),
            VLine(style=demo_separator(line_width=3.0f0, color=SECONDARY)),
        ],
        spacing=10.0f0),
        style=demo_page()
    )
end

screenshot(MyApp, "vline_example.svg", 812, 200);
nothing #hide
```

![VLine Example](vline_example.svg)
