# Palette

The examples are drawn in this palette. Save the file below as `palette.jl` and run
`include("palette.jl")` once before an example, which then finds it with `using Main.DocsPalette`.

```@example Palette
using Fugl
using Main.DocsPalette

swatch(name, color) = FixedWidth(IntrinsicColumn([
    FixedHeight(Container(style=ContainerStyle(background_color=color, border_color=BORDER,
        border_width=1.0f0, corner_radius=6.0f0)), 50.0f0),
    Fugl.TextLabel(name, style=demo_muted_text(size_points=12))
], spacing=6.0f0), 115.0f0)

function MyApp()
    Container(
        IntrinsicColumn([
            IntrinsicRow([swatch("BACKGROUND", BACKGROUND), swatch("SURFACE", SURFACE), swatch("RAISED", RAISED),
                swatch("TEXT", TEXT), swatch("MUTED", MUTED)], spacing=10.0f0),
            IntrinsicRow([swatch("PRIMARY", PRIMARY), swatch("PRIMARY_LIGHT", PRIMARY_LIGHT), swatch("ACTIVE", ACTIVE),
                swatch("SECONDARY", SECONDARY), swatch("SUCCESS", SUCCESS), swatch("DANGER", DANGER)], spacing=10.0f0)
        ], spacing=16.0f0),
        style=demo_page()
    )
end

screenshot(MyApp, "palette.svg", 812, 220);
nothing #hide
```

![Palette](palette.svg)

```@eval
import Markdown, Fugl
source = read(joinpath(pkgdir(Fugl), "docs", "src", "palette.jl"), String)
Markdown.MD(Markdown.Code("julia", source))
```
