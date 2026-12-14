"""
    ColorPickerStyle

Appearance of a `ColorPicker`: the sizes of its three controls (the saturation/value
gradient field, the hue strip, the optional alpha strip) plus the marker and border look shared
by all of them.

The field's height is whatever vertical space is left after the strips and spacing, so a picker
laid out in a taller box grows its gradient rather than its sliders.
"""
struct ColorPickerStyle
    strip_height::Float32          # Height of the hue (and alpha) strips
    spacing::Float32               # Gap between the field and the strips
    min_field_height::Float32      # Field never collapses below this, even in a short box
    corner_radius::Float32
    border_color::Vec4{Float32}
    border_width::Float32
    marker_radius::Float32         # Radius of the ring marker on the gradient field
    marker_color::Vec4{Float32}    # Inner ring — light, for dark colors
    marker_outline_color::Vec4{Float32}  # Outer ring — dark, so the marker reads on light colors
    marker_width::Float32
    handle_width::Float32          # Width of the strip handles
    show_alpha::Bool
    checker_size::Float32          # Transparency checkerboard cell size
    checker_color_a::Vec4{Float32}
    checker_color_b::Vec4{Float32}
    anti_aliasing_width::Float32
end

function ColorPickerStyle(;
    strip_height::Real=14.0f0,
    spacing::Real=8.0f0,
    min_field_height::Real=60.0f0,
    corner_radius::Real=3.0f0,
    border_color::Vec4{Float32}=Vec4{Float32}(0.30f0, 0.30f0, 0.35f0, 1.0f0),
    border_width::Real=1.0f0,
    marker_radius::Real=6.0f0,
    marker_color::Vec4{Float32}=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    marker_outline_color::Vec4{Float32}=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.65f0),
    marker_width::Real=2.0f0,
    handle_width::Real=6.0f0,
    show_alpha::Bool=true,
    checker_size::Real=6.0f0,
    checker_color_a::Vec4{Float32}=Vec4{Float32}(0.75f0, 0.75f0, 0.78f0, 1.0f0),
    checker_color_b::Vec4{Float32}=Vec4{Float32}(0.55f0, 0.55f0, 0.58f0, 1.0f0),
    anti_aliasing_width::Real=1.5f0
)
    return ColorPickerStyle(
        Float32(strip_height), Float32(spacing), Float32(min_field_height),
        Float32(corner_radius), border_color, Float32(border_width),
        Float32(marker_radius), marker_color, marker_outline_color, Float32(marker_width),
        Float32(handle_width), show_alpha,
        Float32(checker_size), checker_color_a, checker_color_b,
        Float32(anti_aliasing_width)
    )
end

"""
    ColorPickerStyle(style; kwargs...)

Copy-constructor: rebuild with selected fields replaced.
"""
function ColorPickerStyle(style::ColorPickerStyle;
    strip_height=style.strip_height,
    spacing=style.spacing,
    min_field_height=style.min_field_height,
    corner_radius=style.corner_radius,
    border_color=style.border_color,
    border_width=style.border_width,
    marker_radius=style.marker_radius,
    marker_color=style.marker_color,
    marker_outline_color=style.marker_outline_color,
    marker_width=style.marker_width,
    handle_width=style.handle_width,
    show_alpha=style.show_alpha,
    checker_size=style.checker_size,
    checker_color_a=style.checker_color_a,
    checker_color_b=style.checker_color_b,
    anti_aliasing_width=style.anti_aliasing_width
)
    return ColorPickerStyle(;
        strip_height=strip_height, spacing=spacing, min_field_height=min_field_height,
        corner_radius=corner_radius, border_color=border_color, border_width=border_width,
        marker_radius=marker_radius, marker_color=marker_color,
        marker_outline_color=marker_outline_color, marker_width=marker_width,
        handle_width=handle_width, show_alpha=show_alpha, checker_size=checker_size,
        checker_color_a=checker_color_a, checker_color_b=checker_color_b,
        anti_aliasing_width=anti_aliasing_width
    )
end
