"""
Vertical line separator that fills available height
"""
struct VerticalLineView <: SizedView
    style::SeparatorStyle
    end_length::Float32  # Extra length on each side beyond assigned height (can be negative for undersizing)

    function VerticalLineView(style::SeparatorStyle=SeparatorStyle(), end_length::Float32=0.0f0)
        return new(style, end_length)
    end
end

"""
Vertical line separator that fills available height.
"""
VerticalLine(; style::SeparatorStyle=SeparatorStyle(), end_length::Float32=0.0f0) = VerticalLineView(style, end_length)
VerticalLine(style::SeparatorStyle, end_length::Float32=0.0f0) = VerticalLineView(style, end_length)

"""
Convenience constructor for vertical line
"""
VLine(; style::SeparatorStyle=SeparatorStyle(), end_length::Float32=0.0f0) = VerticalLineView(style, end_length)
VLine(style::SeparatorStyle, end_length::Float32=0.0f0) = VerticalLineView(style, end_length)

function measure(view::VerticalLineView)::Tuple{Float32,Float32}
    # Width: line width, Height: fill available (Inf32)
    return (view.style.line_width, Inf32)  # Width and height
end

function apply_layout(view::VerticalLineView, x::Float32, y::Float32, width::Float32, height::Float32)
    # Use the assigned position and size, but extend height by end_length on both sides
    actual_height = height + 2 * view.end_length
    actual_y = y - view.end_length  # Move down by end_length to center the extension
    return (x, actual_y, width, actual_height)
end

function interpret_view(view::VerticalLineView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Draw a vertical line rectangle
    x, actual_y, width, actual_height = apply_layout(view, x, y, width, height)

    # Create positions for a rectangle representing the line
    positions = Point2f[
        Point2f(x, actual_y),                                         # Bottom-left
        Point2f(x + view.style.line_width, actual_y),                 # Bottom-right
        Point2f(x + view.style.line_width, actual_y + actual_height), # Top-right
        Point2f(x, actual_y + actual_height)                          # Top-left
    ]

    draw_rectangle(
        current_backend(),
        positions,
        view.style.color,
        projection_matrix
    )
end

function measure_width(view::VerticalLineView, available_height::Float32)::Float32
    return view.style.line_width
end

function preferred_width(view::VerticalLineView)::Bool
    return true
end

# A vertical line takes whatever height it is given and asks for none.
function measure_height(view::VerticalLineView, available_width::Float32)::Float32
    return 0.0f0
end
