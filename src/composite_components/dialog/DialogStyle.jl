"""
How a `Dialog` looks: the overlay darkening what is behind it, its frame, the title bar and its
close button, and how large the corner grips and side bands that resize it are; and how long
filling the parent takes.
"""
struct DialogStyle
    overlay_color::Vec4{Float32}          # Darkens the background while the dialog is open
    frame::ContainerStyle                 # Background, border, corner radius and padding
    title_style::TextStyle
    separator_color::Vec4{Float32}        # The line under the title bar
    separator_width::Float32
    title_spacing::Float32                # Gap above and below the separator
    close_button_size::Float32            # Side of the close button's square
    close_glyph_color::Vec4{Float32}
    close_hover_glyph_color::Vec4{Float32}
    close_hover_background::Vec4{Float32}
    close_glyph_width::Float32            # Stroke width of the ✕
    resize_grip_size::Float32             # Side of the square at each corner that resizes
    resize_edge_size::Float32             # Depth of the band inside each side that resizes
    maximize_duration::Float32            # Seconds filling the parent takes, and going back; 0 for at once
end

function DialogStyle(;
    overlay_color::Vec4{Float32}=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.5f0),
    frame::ContainerStyle=ContainerStyle(padding=10.0f0, corner_radius=8.0f0),
    title_style::TextStyle=TextStyle(size_points=18),
    separator_color::Vec4{Float32}=frame.border_color,
    separator_width::Real=1.0f0,
    title_spacing::Real=5.0f0,
    close_button_size::Real=22.0f0,
    close_glyph_color::Vec4{Float32}=title_style.color,
    close_hover_glyph_color::Vec4{Float32}=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    close_hover_background::Vec4{Float32}=Vec4{Float32}(0.75f0, 0.2f0, 0.2f0, 1.0f0),
    close_glyph_width::Real=1.5f0,
    resize_grip_size::Real=14.0f0,
    resize_edge_size::Real=6.0f0,
    maximize_duration::Real=0.2f0
)
    return DialogStyle(overlay_color, frame, title_style, separator_color, Float32(separator_width),
        Float32(title_spacing), Float32(close_button_size), close_glyph_color, close_hover_glyph_color,
        close_hover_background, Float32(close_glyph_width), Float32(resize_grip_size),
        Float32(resize_edge_size), Float32(maximize_duration))
end
