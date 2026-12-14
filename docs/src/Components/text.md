# Text

``` @example TextExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    BaseContainer(
        Text("Some Text", style=demo_text()),
        style=demo_page()
    )
end

screenshot(MyApp, "text.svg", 812, 150);
nothing #hide
```

![Text](text.svg)

## Wrapping

The `Text` component support wrapping by default.

``` @example TextWrappingExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    BaseContainer(
        Text("Some strings may be too long to fit, and must be drawn over multiple lines.", style=demo_text()),
        style=demo_page()
    )
end

screenshot(MyApp, "text_wrap.svg", 400, 150);
nothing #hide
```

![Text wrapping](text_wrap.svg)

## Text Clipping

By setting `wrap_text=false`, text will be rendered on a single line and clipped if it exceeds the container width.

``` @example TextClippingExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    BaseContainer(
        Column([
            Text("This text will wrap normally because wrap_text is true by default", wrap_text=true, style=demo_text()),
            Text("This very long text will be clipped instead of wrapping to multiple lines", wrap_text=false, style=demo_text())
        ], spacing=10.0),
        style=demo_page()
    )
end

screenshot(MyApp, "text_clip.svg", 400, 150);
nothing #hide
```

![Text clipping vs wrapping](text_clip.svg)

## Glyph Culling

Any glyph whose bounding box does not fit completely inside the available space is automatically culled — no partial characters are ever drawn.
This happens both horizontally (when `wrap_text=false` and the text is wider than its container) and vertically (when a fixed height is too small to show all wrapped lines).

```@example GlyphCullingExample
using Fugl
using Fugl: Text
using Main.DocsPalette

long_text = "Glyph culling clips at the character boundary — no partial letters"

bounds_style = demo_page(
    border_color = BORDER,
    border_width = 1.0f0,
    padding      = 0.0f0
)

function MyApp()
    BaseContainer(
        Column([
            # Unconstrained — full text visible
            BaseContainer(
                Text(long_text, wrap_text=false, style=demo_text()),
                style=bounds_style
            ),
            # Narrow fixed width — outermost glyphs that don't fit are culled
            FixedWidth(
                BaseContainer(
                    Text(long_text, wrap_text=false, style=demo_text()),
                    style=bounds_style
                ),
                220.0f0
            ),
        ], spacing=10.0),
        style=demo_page(padding=16.0f0)
    )
end

screenshot(MyApp, "text_glyph_culling.svg", 812, 120);
nothing #hide
```

![Glyph culling](text_glyph_culling.svg)

``` @example TextAlignement
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    BaseContainer(
        Column([
            Text("Align left",   horizontal_align=:left, style=demo_text()), 
            Text("Align center", horizontal_align=:center, style=demo_text()), 
            Text("Align right",  horizontal_align=:right, style=demo_text())
        ], spacing=0.0);
        style=demo_page(padding=0.0f0)
    )
end

screenshot(MyApp, "text_align.svg", 812, 150);
nothing #hide
```

![Text horizontal alignement](text_align.svg)

## Vertical Alignement

``` @example TextVerticalAlignment
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    BaseContainer(
        Row([
            Text("Align top",    vertical_align=:top, style=demo_text()), 
            Text("Align middle", vertical_align=:middle, style=demo_text()), 
            Text("Align bottom", vertical_align=:bottom, style=demo_text())
        ], spacing=0.0);
        style=demo_page(padding=0.0f0)
    )
end

screenshot(MyApp, "text_vertical_align.svg", 812, 150);
nothing #hide
```

![Text vertical alignment](text_vertical_align.svg)

## Word Wrapping with Vertical Alignment

Word wrapping also respects vertical alignment, centering or positioning the entire wrapped text block as a unit.

``` @example WrappedVerticalAlignment
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    BaseContainer(
        Row(
            BaseContainer(
                Text("This long text will wrap to multiple lines and be aligned as a block at the top", 
                     vertical_align=:top, horizontal_align=:center, wrap_text=true, style=demo_text()),
                style=ContainerStyle(background_color=BORDER)
            ),
            BaseContainer(
                Text("This long text will wrap to multiple lines and be centered as a complete block in the middle", 
                     vertical_align=:middle, horizontal_align=:center, wrap_text=true, style=demo_text()),
                style=ContainerStyle(background_color=PRIMARY)
            ),
            BaseContainer(
                Text("This long text will wrap to multiple lines and be positioned as a block at the bottom", 
                     vertical_align=:bottom, horizontal_align=:center, wrap_text=true, style=demo_text()),
                style=ContainerStyle(background_color=SURFACE)
            )
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "wrapped_vertical_align.svg", 600, 200);
nothing #hide
```

![Wrapped text vertical alignment](wrapped_vertical_align.svg)

## Text Style

Style is handeled by the `TextStyle` struct.

``` @example TextVerticalAlignment
using Fugl
using Fugl: Text
using Main.DocsPalette

my_style = TextStyle(
    size_points=32,
    color=PRIMARY_LIGHT,
)

function MyApp()
    Container(
        Text("Some text"; style=my_style),
        style=demo_page()
    )
end

screenshot(MyApp, "text_style.svg", 812, 150);
nothing #hide
```

![Text Style Example](text_style.svg)

## Font

You can load any font with the package. The package uses the [JuliaMono](https://juliamono.netlify.app/) font by default.
This is a font with a [vast glyph coverage](https://juliamono.netlify.app/glyphs/). It is particulartly suitable for scientific applications.

To load a custom font:

```julia
Fugl.get_font_by_path(:my_custom_font, "/path/to/font.ttf")
my_style = TextStyle(font_cache_key=:my_custom_font, size_points=32, color=Vec4f(0.53, 0.72, 0.71, 1.0))
```

## Text Rotation

Text can be rotated by wrapping it with the `Rotate` component. Positive angles rotate counter-clockwise.

``` @example TextRotationExample
using Fugl
using Fugl: Text, Rotate
using Main.DocsPalette

function MyApp()
    Container(
        Padding(Row([
            Rotate(Text("0°", horizontal_align=:center, vertical_align=:middle, style=demo_text()), rotation_degrees=0.0f0),
            Rotate(Text("45°", horizontal_align=:center, vertical_align=:middle, style=demo_text()), rotation_degrees=45.0f0),
            Rotate(Text("90°", horizontal_align=:center, vertical_align=:middle, style=demo_text()), rotation_degrees=90.0f0)
        ], spacing=20.0), 20.0f0),
        style=demo_page()
    )
end

screenshot(MyApp, "text_rotation.svg", 300, 150);
nothing #hide
```

![Text Rotation Example](text_rotation.svg)
