"""
Style for scroll area appearance
"""
struct ScrollAreaStyle
    scrollbar_width::Float32
    scrollbar_color::Vec4f
    scrollbar_background_color::Vec4f
    scrollbar_hover_color::Vec4f
    corner_color::Vec4f  # Color for the corner where scrollbars meet
    corner_radius::Float32
    scrollbar_gap::Float32  # Space between the content and the scrollbar
end

function ScrollAreaStyle(;
    scrollbar_width::Float32=12.0f0,
    scrollbar_color::Vec4f=Vec4f(0.6, 0.6, 0.6, 1.0),
    scrollbar_background_color::Vec4f=Vec4f(0.9, 0.9, 0.9, 1.0),
    scrollbar_hover_color::Vec4f=Vec4f(0.4, 0.4, 0.4, 1.0),
    corner_color::Vec4f=Vec4f(0.9, 0.9, 0.9, 1.0),
    corner_radius::Float32=4.0f0,
    scrollbar_gap::Float32=4.0f0
)
    return ScrollAreaStyle(
        scrollbar_width, scrollbar_color, scrollbar_background_color,
        scrollbar_hover_color, corner_color, corner_radius, scrollbar_gap
    )
end