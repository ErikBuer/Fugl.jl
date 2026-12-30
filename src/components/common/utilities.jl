"""
    generate_rectangle_vertices(x, y, width, height)

The four corners of the rectangle whose top-left corner is (`x`, `y`): top-left, bottom-left,
bottom-right, top-right — as the `RectangleCorners` the rectangle primitives take.
"""
generate_rectangle_vertices(x::Float32, y::Float32, width::Float32, height::Float32)::RectangleCorners =
    RectangleCorners(
        Point2f(x, y),
        Point2f(x, y + height),
        Point2f(x + width, y + height),
        Point2f(x + width, y),
    )

"""
    inside_component(view, x, y, width, height, mouse_x, mouse_y) -> Bool

Whether `(mouse_x, mouse_y)` is over the rectangle `(x, y, width, height)` **and** within the
currently active hit-test clip (see `pointer_in_clip`/`with_input_clip`). Only ever called
during the `detect_click` input pass, so consulting the clip makes every pointer-target
decision respect the same clipping the renderer applies — content scrolled out of a viewport
is not "inside" its enclosing component even though its layout rect extends past the viewport.
When no clip is active (the common case, and the render/screenshot path) this reduces to a plain
bounds test.
"""
function inside_component(view::AbstractView, x::Float32, y::Float32, width::Float32, height::Float32, mouse_x::Float32, mouse_y::Float32)::Bool
    return mouse_x >= x && mouse_x <= x + width && mouse_y >= y && mouse_y <= y + height &&
           pointer_in_clip(mouse_x, mouse_y)
end

"""
Whether `button` is held after a press inside the component — where a drag that is still going
on began, wherever the pointer is now.
"""
function pressed_inside(view::AbstractView, x::Float32, y::Float32, width::Float32, height::Float32,
    input::InputState, button::MouseButton=LeftButton)::Bool
    start = input.drag_start_position[button]
    return start !== nothing && inside_component(view, x, y, width, height, start[1], start[2])
end