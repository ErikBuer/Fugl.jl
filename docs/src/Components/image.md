# Image

## Image from file

``` @example LogoImageExample
using Fugl
using Main.DocsPalette

function MyApp()
    Card(
        "Image", title_align=:center,
        Image("../assets/julia_logo.png"),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "logo_image.svg", 812, 400);
nothing #hide
```

![Logo Image](logo_image.svg)

## SVG image

`Image` also draws an SVG file. It is measured at the size the document declares and rasterized
at the size it is drawn, so an icon stays sharp at any size and screen density.

``` @example SvgImageExample
using Fugl
using Main.DocsPalette

svg_file = "../assets/filter_response.svg"

function MyApp()
    return Container(
        Row([
            Card(
                "Declared size", title_align=:center,
                IntrinsicSize(Image(svg_file)),
                style=demo_card(),
                title_style=demo_title()
            ),
            Card(
                "Scaled up", title_align=:center,
                FixedSize(Image(svg_file), 330, 220),
                style=demo_card(),
                title_style=demo_title()
            )
        ], spacing=0.0),
        style=demo_page()
    )
end

screenshot(MyApp, "svg_image.svg", 812, 320);
nothing #hide
```

![SVG Image](svg_image.svg)

## Image from matrix

You can also load matrixes as images.

``` @example MatrixImageExample
using Fugl
using Main.DocsPalette
using ColorTypes
using FixedPointNumbers

size_x, size_y = 256, 256

rgba_matrix = Matrix{RGBA{N0f8}}(undef, size_y, size_x)
center_x, center_y = size_x / 2, size_y / 2

for j in 1:size_y
    for i in 1:size_x
        # Normalized coordinates from -1 to 1
        x = (i - center_x) / (size_x / 2)
        y = (j - center_y) / (size_y / 2)

        # Distance from center
        r = sqrt(x^2 + y^2)

        # Angle for radial patterns
        θ = atan(y, x)

        # Create a smooth radial gradient with subtle spiral pattern
        intensity = exp(-r^2 / 0.8) * (1 + 0.3 * sin(6 * θ + 2 * r))
        intensity = clamp(intensity, 0.0, 1.0)

        # Create appealing color gradients
        red = intensity * 0.8 + 0.1
        green = intensity * 0.4 + 0.2 * sin(4 * θ)
        blue = intensity * 0.9 + 0.1 * cos(8 * θ)

        # Clamp and convert to N0f8
        red = clamp(red, 0.0, 1.0)
        green = clamp(green, 0.0, 1.0)  
        blue = clamp(blue, 0.0, 1.0)

        rgba_matrix[j, i] = RGBA{N0f8}(red, green, blue, 1.0)
    end
end

# Card style
card_style = ContainerStyle(
    background_color=SURFACE,
    border_color=BORDER,
    border_width=1.5f0,
    padding=12.0f0,
    corner_radius=6.0f0,
    anti_aliasing_width=1.0f0
)

# Title style
card_title_style = TextStyle(
    size_points=18,
    color=TEXT
)

function MyApp()
    Card(
        "Matrix Image - Dark Theme", 
        title_align=:center,
        Image(rgba_matrix),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "matrix_image.svg", 812, 400);
nothing #hide
```

![Matrix as image](matrix_image.svg)

## Intrinsic Size Example

Images naturally use their intrinsic size (original dimensions). You can wrap them in `IntrinsicSize` to ensure they maintain their natural proportions:

``` @example IntrinsicSizeExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    Card(
        "Intrinsic Size - Original Dimensions", title_align=:center,
        IntrinsicSize(Image("../assets/julia_logo.png")),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "intrinsic_image.svg", 812, 400);
nothing #hide
```

![Intrinsic Size Image](intrinsic_image.svg)

## Fixed Size Example

You can control the exact size of images using `FixedSize`. The image will scale proportionally to fit within the specified dimensions:

``` @example FixedSizeExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    return Container(
        Row([
            Card(
                "100x100", title_align=:center,
                FixedSize(Image("../assets/julia_logo.png"), 100, 100),
                style=demo_card(),
                title_style=demo_title()
            ),
            Card(
                "200x100", title_align=:center,
                FixedSize(Image("../assets/julia_logo.png"), 200, 100),
                style=demo_card(),
                title_style=demo_title()
            ),
            Card(
                "150x150", title_align=:center,
                FixedSize(Image("../assets/julia_logo.png"), 150, 150),
                style=demo_card(),
                title_style=demo_title()
            )
        ], spacing=0.0),
        style=demo_page()
    )
end

screenshot(MyApp, "fixed_size_images.svg", 812, 440);
nothing #hide
```

![Fixed Size Images](fixed_size_images.svg)

## Alignment Example

You can control how images are aligned within their containers using `AlignVertical` and `AlignHorizontal`:

``` @example AlignmentExample
using Fugl
using Fugl: Text
using Main.DocsPalette

function MyApp()
    return Container(
        Row([
            Card(
                "Top", title_align=:center,
                AlignVertical(
                    FixedSize(Image("../assets/julia_logo.png"), 80, 80),
                    :top
                ),
                style=demo_card(),
                title_style=demo_title()

            ),
            Card(
                "Middle", title_align=:center,
                AlignVertical(
                    FixedSize(Image("../assets/julia_logo.png"), 80, 80),
                    :middle
                ),
                style=demo_card(),
                title_style=demo_title()
            ),
            Card(
                "Bottom", title_align=:center,
                AlignVertical(
                    FixedSize(Image("../assets/julia_logo.png"), 80, 80),
                    :bottom
                ),
                style=demo_card(),
                title_style=demo_title()
            )
        ], spacing=0.0),
        style=demo_page()
    )
end

screenshot(MyApp, "aligned_images.svg", 812, 440);
nothing #hide
```

![Aligned Images](aligned_images.svg)

## Missing Image Example

When an image path is empty or the file doesn't exist, a placeholder is shown:

``` @example MissingImageExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(Image(""), style=demo_page())
end

screenshot(MyApp, "missing_image.svg", 812, 300);
nothing #hide
```

![Missing Image](missing_image.svg)
