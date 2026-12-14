# Polar Stem Plot

Polar stem plots display data as radial lines extending from the origin (r=0) to each data point, with markers at the endpoints. They're useful for visualizing discrete samples in polar coordinates.

## Basic Example

``` @example PolarStemBasic
using Fugl
using Fugl: Text
using Main.DocsPalette

# Create data points at regular angular intervals
theta = range(0, 2π, length=12)
r = 0.5f0 .+ 0.3f0 .* sin.(3.0f0 .* theta)

# Styling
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
        "Basic Polar Stem Plot",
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

screenshot(MyApp, "polarStemBasic.svg", 812, 812);
nothing #hide
```

![Basic Polar Stem](polarStemBasic.svg)

## Multiple Data Series

``` @example PolarStemMultiple
using Fugl
using Fugl: Text
using Main.DocsPalette

# Create two data series at different frequencies
theta = range(0, 2π, length=16)
r1 = 0.7f0 .+ 0.2f0 .* cos.(2.0f0 .* theta)
r2 = 0.4f0 .+ 0.15f0 .* cos.(4.0f0 .* theta)

# Styling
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
    theta_start=Float32(π/2),  # 0° points up
    theta_direction=:counterclockwise,
    num_angular_lines=8,
    angular_label_format=:degrees
)

function MyApp()
    Card(
        "Multiple Stem Series",
        PolarPlot(
            [
                PolarStem(
                    Float32.(r1),
                    Float32.(theta),
                    line_color=DANGER,
                    line_width=2.0f0,
                    fill_color=DANGER,
                    border_color=BORDER,
                    marker_size=9.0f0,
                    border_width=1.5f0
                ),
                PolarStem(
                    Float32.(r2),
                    Float32.(theta),
                    line_color=PRIMARY,
                    line_width=2.0f0,
                    fill_color=PRIMARY,
                    border_color=BORDER,
                    marker_size=9.0f0,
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

screenshot(MyApp, "polarStemMultiple.svg", 812, 812);
nothing #hide
```

![Multiple Stem Series](polarStemMultiple.svg)

## Combined with Other Elements

Stem plots can be combined with line and scatter plots for comprehensive data visualization:

``` @example PolarStemCombined
using Fugl
using Fugl: Text
using Main.DocsPalette

# Continuous curve data
theta_line = range(0, 2π, length=200)
r_line = 0.6f0 .+ 0.3f0 .* cos.(3.0f0 .* theta_line)

# Sampled data
theta_stem = range(0, 2π, length=12)
r_stem = 0.6f0 .+ 0.3f0 .* cos.(3.0f0 .* theta_stem)

# Styling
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
        "Stem + Continuous Curve",
        PolarPlot(
            [
                # Continuous curve (underlying function)
                PolarLine(
                    Float32.(r_line),
                    Float32.(theta_line),
                    color=with_alpha(SURFACE, 0.5),
                    width=1.5f0
                ),
                # Discrete samples
                PolarStem(
                    Float32.(r_stem),
                    Float32.(theta_stem),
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

screenshot(MyApp, "polarStemCombined.svg", 812, 812);
nothing #hide
```

![Combined Plot](polarStemCombined.svg)

