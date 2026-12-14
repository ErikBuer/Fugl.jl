# Polar Plot

``` @example PolarPlotExample
using Fugl
using Fugl: Text
using Main.DocsPalette

# Create a rose curve: r = 1 + 0.5*cos(5θ)
theta = range(0, 2π, length=200)
r = 1.0f0 .+ 0.5f0 .* cos.(5.0f0 .* theta)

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

# Rose curve style - dark theme
rose_style = PolarStyle(
    background_color=SURFACE,
    show_radial_grid=true,
    show_angular_grid=true,
    radial_grid_color=BORDER,
    angular_grid_color=BORDER,
    show_outer_circle=true,
    outer_circle_color=TEXT,
    outer_circle_width=2.0f0,
    label_color=TEXT
)

# Configure state: 0° points to the right (default)
polar_state = PolarState(
    theta_start=0.0f0,               # 0 radians = right/east
    theta_direction=:counterclockwise,
    num_angular_lines=12,            # Every 30 degrees
    angular_label_format=:degrees
)

function MyApp()
    Card(
        "Dark Theme Polar Plot",
        PolarPlot(
            [PolarLine(
                Float32.(r),
                Float32.(theta),
                color=DANGER,
                width=2.5f0
            )],
            rose_style,
            polar_state
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "polarPlot.svg", 800, 800);
nothing #hide
```

![Polar Plot](polarPlot.svg)

## Custom Orientation Example

``` @example PolarOrientationExample
using Fugl
using Fugl: Text
using Main.DocsPalette

# Create spiral pattern
theta = range(0, 4π, length=300)
r = theta ./ (4π)  # Spiral from 0 to 1

# Card style
card_style = ContainerStyle(
    background_color=SURFACE,
    border_color=BORDER,
    border_width=1.5f0,
    padding=12.0f0,
    corner_radius=6.0f0,
    anti_aliasing_width=1.0f0
)

card_title_style = TextStyle(
    size_points=18,
    color=TEXT
)

# Polar style
polar_style = PolarStyle(
    background_color=SURFACE,
    show_radial_grid=true,
    show_angular_grid=true,
    radial_grid_color=BORDER,
    angular_grid_color=BORDER,
    show_outer_circle=true,
    outer_circle_color=TEXT,
    outer_circle_width=2.0f0,
    label_color=TEXT
)

# Configure state: 0° points up (π/2 radians)
polar_state = PolarState(
    theta_start=Float32(π / 2),        # 0 radians now points up/north
    theta_direction=:counterclockwise,
    num_radial_circles=5,
    num_angular_lines=8,
    angular_label_format=:degrees
)

function MyApp()
    Card(
        "Polar Plot - Custom Orientation",
        PolarPlot(
            [
                PolarLine(
                    Float32.(r),
                    Float32.(theta),
                    color=PRIMARY_LIGHT,
                    width=2.0f0
                )
            ],
            polar_style,
            polar_state
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "polarOrientation.svg", 800, 800);
nothing #hide
```

![Polar Orientation](polarOrientation.svg)

## Multiple Data Series Example

``` @example PolarMultiSeriesExample
using Fugl
using Fugl: Text
using Main.DocsPalette

# Create three different polar patterns
theta = range(0, 2π, length=150)

# Rose curve with 3 petals
r1 = 1.0f0 .+ 0.5f0 .* cos.(3.0f0 .* theta)

# Rose curve with 5 petals (smaller)
r2 = 0.7f0 .+ 0.3f0 .* cos.(5.0f0 .* theta)

# Circle
r3 = fill(0.5f0, length(theta))

# Card style
card_style = ContainerStyle(
    background_color=SURFACE,
    border_color=BORDER,
    border_width=1.5f0,
    padding=12.0f0,
    corner_radius=6.0f0
)

card_title_style = TextStyle(
    size_points=18,
    color=TEXT
)

# Polar style
polar_style = PolarStyle(
    background_color=SURFACE,
    show_radial_grid=true,
    show_angular_grid=true,
    radial_grid_color=BORDER,
    angular_grid_color=BORDER,
    show_outer_circle=true,
    outer_circle_color=TEXT,
    outer_circle_width=2.0f0,
    label_color=TEXT
)

polar_state = PolarState(
    theta_start=0.0f0,
    theta_direction=:counterclockwise,
    num_angular_lines=12,
    angular_label_format=:degrees
)

function MyApp()
    Card(
        "Multiple Polar Data Series",
        PolarPlot(
            [
                PolarLine(
                    Float32.(r1),
                    Float32.(theta),
                    color=DANGER,
                    width=2.5f0
                ),
                PolarLine(
                    Float32.(r2),
                    Float32.(theta),
                    color=PRIMARY_LIGHT,
                    width=2.5f0
                ),
                PolarLine(
                    Float32.(r3),
                    Float32.(theta),
                    color=PRIMARY,
                    width=2.0f0
                )
            ],
            polar_style,
            polar_state
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "polarMultiSeries.svg", 800, 800);
nothing #hide
```

![Polar Multi Series](polarMultiSeries.svg)

## Stem Plot Example

``` @example PolarStemExample
using Fugl
using Fugl: Text
using Main.DocsPalette

# Create data points at regular angular intervals
theta = range(0, 2π, length=12)
r = 0.5f0 .+ 0.3f0 .* sin.(3.0f0 .* theta)

# Card style
card_style = ContainerStyle(
    background_color=SURFACE,
    border_color=BORDER,
    border_width=1.5f0,
    padding=12.0f0,
    corner_radius=6.0f0
)

card_title_style = TextStyle(
    size_points=18,
    color=TEXT
)

# Polar style
polar_style = PolarStyle(
    background_color=SURFACE,
    show_radial_grid=true,
    show_angular_grid=true,
    radial_grid_color=BORDER,
    angular_grid_color=BORDER,
    show_outer_circle=true,
    outer_circle_color=TEXT,
    outer_circle_width=2.0f0,
    label_color=TEXT
)

polar_state = PolarState(
    theta_start=0.0f0,
    theta_direction=:counterclockwise,
    num_angular_lines=12,
    angular_label_format=:degrees
)

function MyApp()
    Card(
        "Polar Stem Plot",
        PolarPlot(
            [
                PolarStem(
                    Float32.(r),
                    Float32.(theta),
                    line_color=PRIMARY_LIGHT,
                    line_width=2.0f0,
                    fill_color=PRIMARY_LIGHT,
                    border_color=BORDER,
                    marker_size=10.0f0,
                    border_width=1.5f0
                )
            ],
            polar_style,
            polar_state
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "polarStem.svg", 812, 812);
nothing #hide
```

![Polar Stem](polarStem.svg)
