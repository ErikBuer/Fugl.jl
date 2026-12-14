using Fugl
using Fugl: Text

# One point at r = 1, θ = 60° (π/3), with the polar plot's defaults: θ = 0 to the right, counter-clockwise.
# It should sit on the unit circle up and to the right, two thirds of the way from 0° to 90° — at
# (x, y) = (cos 60°, sin 60°) = (0.5, 0.866). Drawn at 300° (below the axis), the plot turns clockwise.

point_style = PolarStyle(
    background_color=Vec4f(0.08, 0.10, 0.14, 1.0),
    radial_grid_color=Vec4f(0.25, 0.25, 0.30, 1.0),
    angular_grid_color=Vec4f(0.25, 0.25, 0.30, 1.0),
    outer_circle_color=Vec4f(0.9, 0.9, 0.95, 1.0),
    label_color=Vec4f(0.9, 0.9, 0.95, 1.0),
    label_size_points=12
)

# r_max 1.2 in six rings puts a ring on the unit circle.
polar_state = Ref(PolarState(r_max=1.2f0, auto_scale_r=false, num_radial_circles=6, num_angular_lines=12))

function MyApp()
    IntrinsicColumn(
        PolarPlot(
            [PolarScatter([1.0], [π / 3]; fill_color=Vec4f(0.55, 0.78, 1.0, 1.0), marker_size=8.0f0, border_width=0.0f0)],
            point_style,
            polar_state[],
            (new_state) -> polar_state[] = new_state
        ),
        Fugl.Text("r = 1, θ = 60°: on the unit circle, up and to the right, at (0.5, 0.866)",
            style=TextStyle(size_points=14, color=Vec4f(0.9, 0.9, 0.95, 1.0)))
    )
end

Fugl.run(MyApp,
    title="Polar Orientation Demo",
    window_width_points=600,
    window_height_points=640
)
