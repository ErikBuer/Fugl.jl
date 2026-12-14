"""
Draw radial grid circles at specified radii.
"""
function draw_radial_circles(
    center_x::Float32,
    center_y::Float32,
    radii::Vector{Float32},
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.0f0,
    num_segments::Int=100
)
    # Draw each circle using line segments
    for radius in radii
        # Generate circle points
        x_points = Float32[]
        y_points = Float32[]

        for i in 0:num_segments
            angle = 2.0f0 * Float32(π) * i / num_segments
            x = center_x + radius * cos(angle)
            y = center_y + radius * sin(angle)
            push!(x_points, x)
            push!(y_points, y)
        end

        # Use identity transform (already in screen coordinates)
        identity_transform(x, y) = (x, y)

        # Draw the circle
        draw_line_plot(
            x_points,
            y_points,
            identity_transform,
            color,
            width,
            SOLID,
            projection_matrix;
            anti_aliasing_width=anti_aliasing_width
        )
    end
end

"""
Draw angular grid lines (spokes) from center.
"""
function draw_angular_lines(
    center_x::Float32,
    center_y::Float32,
    max_radius::Float32,
    angles::Vector{Float32},
    theta_start::Float32,
    theta_direction::Symbol,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.0f0
)
    # Draw each spoke
    for angle in angles
        # Convert polar to Cartesian for the end point
        end_x, end_y = polar_to_cartesian(
            max_radius,
            angle,
            theta_start,
            theta_direction,
            center_x,
            center_y
        )

        # Line from center to edge
        x_points = Float32[center_x, end_x]
        y_points = Float32[center_y, end_y]

        # Use identity transform (already in screen coordinates)
        identity_transform(x, y) = (x, y)

        # Draw the spoke
        draw_line_plot(
            x_points,
            y_points,
            identity_transform,
            color,
            width,
            SOLID,
            projection_matrix;
            anti_aliasing_width=anti_aliasing_width
        )
    end
end

"""
Draw radial tick marks on the outer circle at angular positions.
"""
function draw_radial_ticks(
    center_x::Float32,
    center_y::Float32,
    max_radius::Float32,
    angles::Vector{Float32},
    theta_start::Float32,
    theta_direction::Symbol,
    tick_size::Float32,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.0f0
)
    # Draw tick mark at each angular position
    for angle in angles
        # Outer point (on the circle)
        outer_x, outer_y = polar_to_cartesian(
            max_radius,
            angle,
            theta_start,
            theta_direction,
            center_x,
            center_y
        )

        # Inner point (tick extends inward)
        inner_x, inner_y = polar_to_cartesian(
            max_radius - tick_size,
            angle,
            theta_start,
            theta_direction,
            center_x,
            center_y
        )

        # Draw tick mark
        x_points = Float32[inner_x, outer_x]
        y_points = Float32[inner_y, outer_y]

        identity_transform(x, y) = (x, y)

        draw_line_plot(
            x_points,
            y_points,
            identity_transform,
            color,
            width,
            SOLID,
            projection_matrix;
            anti_aliasing_width=anti_aliasing_width
        )
    end
end

"""
Draw angular tick marks on radial circles.
"""
function draw_angular_ticks(
    center_x::Float32,
    center_y::Float32,
    radii::Vector{Float32},
    theta_start::Float32,
    theta_direction::Symbol,
    tick_size::Float32,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.0f0
)
    # Draw tick marks on each radial circle
    for radius in radii
        # Skip the center
        if radius < 1e-6
            continue
        end

        # Calculate perpendicular direction for tick
        # Tick points radially from theta_start direction
        tick_angle = theta_start

        # Outer point (on the circle)
        outer_x, outer_y = polar_to_cartesian(
            radius,
            tick_angle,
            theta_start,
            theta_direction,
            center_x,
            center_y
        )

        # Inner point (tick extends inward)
        inner_x, inner_y = polar_to_cartesian(
            radius - tick_size,
            tick_angle,
            theta_start,
            theta_direction,
            center_x,
            center_y
        )

        # Draw tick mark
        x_points = Float32[inner_x, outer_x]
        y_points = Float32[inner_y, outer_y]

        identity_transform(x, y) = (x, y)

        draw_line_plot(
            x_points,
            y_points,
            identity_transform,
            color,
            width,
            SOLID,
            projection_matrix;
            anti_aliasing_width=anti_aliasing_width
        )
    end
end

"""
Draw radial labels at specified radii.
"""
function draw_radial_labels(
    center_x::Float32,
    center_y::Float32,
    radii::Vector{Float32},
    r_min::Float32,
    r_max::Float32,
    theta_start::Float32,
    label_color::Vec4f,
    label_size_points::Real,
    significant_digits::Int,
    projection_matrix::Mat4{Float32}
)
    text_style = TextStyle(size_points=label_size_points, color=label_color)
    font = get_font(text_style)

    # Place labels a quarter turn clockwise of the starting direction, as drawn: below the centre for
    # θ = 0 pointing right.
    label_angle = theta_start - Float32(π) / 2.0f0

    # Value spacing between adjacent rings, so labels keep enough decimals to stay distinct
    r_step = length(radii) >= 2 ? (radii[2] - radii[1]) / radii[end] * (r_max - r_min) : nothing

    for (i, radius) in enumerate(radii)
        # Skip the center point
        if radius < 1e-6
            continue
        end

        # Calculate actual r value for this radius
        r_value = r_min + (radius / radii[end]) * (r_max - r_min)

        # Format label; falls back to scientific notation (m×10ⁿ) for extreme magnitudes
        label_text = format_tick_label(r_value, significant_digits; step=r_step)

        # Position label slightly outside the circle
        label_x = center_x + (radius + 5.0f0) * cos(label_angle)
        label_y = center_y - (radius + 5.0f0) * sin(label_angle)   # y grows downward, as in `polar_to_cartesian`

        # Draw label centered on the label position
        draw_text_anchored(font, label_text, label_x, label_y, label_size_points, projection_matrix, label_color;
            anchor_x=:center, anchor_y=:middle)
    end
end

"""
Draw angular labels at specified angles.
"""
const POLAR_ANGLE_LABEL_OFFSET = 15.0f0

"""
What an angle label says: whole degrees, or fractions of π as a radian axis is ticked (π/2, 3π/4, 2π/3).
"""
function polar_angle_label_text(angle::Float32, label_format::Symbol)::String
    label_format == :degrees && return string(round(Int, rad2deg(angle))) * "°"
    return tick_label(PiTicks(), angle, 3)
end

"""
The angles the spokes, their ticks and their labels are drawn at.
"""
function polar_spoke_angles(state::PolarState)::Vector{Float32}
    theta_min, theta_max = state.theta_range
    theta_span = theta_max - theta_min
    return Float32[theta_min + theta_span * i / state.num_angular_lines for i in 0:(state.num_angular_lines-1)]
end

function draw_angular_labels(
    center_x::Float32,
    center_y::Float32,
    max_radius::Float32,
    angles::Vector{Float32},
    theta_start::Float32,
    theta_direction::Symbol,
    label_format::Symbol,
    label_color::Vec4f,
    label_size_points::Real,
    projection_matrix::Mat4{Float32}
)
    text_style = TextStyle(size_points=label_size_points, color=label_color)
    font = get_font(text_style)

    for angle in angles
        label_text = polar_angle_label_text(angle, label_format)

        # Position label beyond max radius
        label_x, label_y = polar_to_cartesian(
            max_radius + POLAR_ANGLE_LABEL_OFFSET,
            angle,
            theta_start,
            theta_direction,
            center_x,
            center_y
        )

        # Draw label centered on the label position
        draw_text_anchored(font, label_text, label_x, label_y, label_size_points, projection_matrix, label_color;
            anchor_x=:center, anchor_y=:middle)
    end
end
