"""
A component that applies rotation transformation to any child component.

The rotation is an affine on the child's coordinates: a vector backend puts it on a group, and the
GL backend puts it in the projection matrix the child draws through. Nothing is rendered offscreen
and resampled, so rotated text is drawn from the glyph atlas exactly as upright text is.
"""
struct RotateView <: AbstractView
    child::AbstractView
    rotation_degrees::Float32
end

"""
    Rotate(child::AbstractView; rotation_degrees::Float32=0.0f0)

Create a rotated wrapper around any child component, turning it about the centre of the area it
is given. Positive angles turn clockwise on screen (y grows downward) — callers working in a
y-up, counter-clockwise convention negate their angle.

The child is laid out at its measured size and drawn through a rotated projection. Anything it
draws through the projection follows the rotation; a scissor rect it pushes itself does not (a
scissor is an axis-aligned window rectangle), so a clipping child such as a scroll area is only
right at a whole number of half turns. An enclosing clip still applies, in window space.
"""
function Rotate(child::AbstractView; rotation_degrees::Float32=0.0f0)
    return RotateView(child, rotation_degrees)
end

"""
Calculate the bounding box of a rotated rectangle.
Returns (width, height) of the axis-aligned bounding box.
"""
function calculate_rotated_bounding_box(width::Float32, height::Float32, rotation_degrees::Float32)::Tuple{Float32,Float32}
    if abs(rotation_degrees) < 0.1f0
        return (width, height)
    end

    rotation_rad = rotation_degrees * π / 180.0f0
    cos_rot = abs(cos(rotation_rad))
    sin_rot = abs(sin(rotation_rad))

    # Calculate bounding box of rotated rectangle
    new_width = width * cos_rot + height * sin_rot
    new_height = width * sin_rot + height * cos_rot

    return (new_width, new_height)
end

function measure(view::RotateView)::Tuple{Float32,Float32}
    child_width, child_height = measure(view.child)
    return calculate_rotated_bounding_box(child_width, child_height, view.rotation_degrees)
end

function apply_layout(view::RotateView, x::Float32, y::Float32, width::Float32, height::Float32)
    # The rotated view takes the full area provided
    return (x, y, width, height)
end

"""
    is_quarter_turn(rotation_degrees)::Bool

Whether the angle is a whole number of quarter turns, so that the rotation maps the pixel grid
onto itself.
"""
function is_quarter_turn(rotation_degrees::Float32)::Bool
    remainder = mod(rotation_degrees, 90.0f0)
    return min(remainder, 90.0f0 - remainder) < 0.1f0
end

"""
    rotate_child_transform(view, x, y, width, height, child_width, child_height)::NTuple{6,Float32}

The affine taking the child's own coordinates (origin at its top-left corner) into the parent's:
the child's centre onto the centre of the allotted area, turned by the view's angle.

On the GL backend, a quarter turn under a snapping text mode also lands the child's origin on a
whole device pixel. A quarter turn maps the pixel grid onto itself, so the glyphs the child snaps
to its own grid then land on the device grid too, and rotated text is exactly as crisp as upright
text — one half-pixel of offset is the difference between that and every stroke smeared across
two pixels.
"""
function rotate_child_transform(view::RotateView, x::Float32, y::Float32, width::Float32, height::Float32,
    child_width::Float32, child_height::Float32)::NTuple{6,Float32}
    centre_x = x + width / 2.0f0
    centre_y = y + height / 2.0f0
    a, b, c, d, e, f = affine_compose(
        affine_compose(affine_translate(centre_x, centre_y), affine_rotate(view.rotation_degrees)),
        affine_translate(-child_width / 2.0f0, -child_height / 2.0f0))

    if !vector_output(current_backend()) && text_raster_mode().snap_positions &&
       is_quarter_turn(view.rotation_degrees)
        scale = render_scale()
        # The rotation part of a quarter turn is exactly 0 and ±1; float noise in cos/sin would
        # otherwise leave a sliver of shear.
        a, b, c, d = round(a), round(b), round(c), round(d)
        e = Float32(round(e * scale)) / scale
        f = Float32(round(f * scale)) / scale
    end
    return (a, b, c, d, e, f)
end

function interpret_view(view::RotateView, x_points::Float32, y_points::Float32, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # `measure` reports Inf for a flexible child, which has no natural size to rotate; give it the
    # space it was allotted instead of propagating a non-finite dimension.
    measured_width, measured_height = measure(view.child)
    child_width = isfinite(measured_width) ? measured_width : width_points
    child_height = isfinite(measured_height) ? measured_height : height_points

    transform = rotate_child_transform(view, x_points, y_points, width_points, height_points,
        child_width, child_height)
    with_affine_transform(projection_matrix, transform) do local_projection
        interpret_view(view.child, 0.0f0, 0.0f0, child_width, child_height, local_projection,
            cursor_position, window_size)
    end
end
