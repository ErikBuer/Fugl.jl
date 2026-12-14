"""
    ColorFieldStyle

Appearance of a `ColorField`: the swatch button, the hex text field beside it, and the
floating panel the picker opens in.

The panel is a fixed size rather than measured from the picker, because it renders through the
overlay system — it is positioned against the window, not laid out by a parent.
"""
struct ColorFieldStyle
    swatch_size::Float32
    swatch_corner_radius::Float32
    swatch_border_color::Vec4{Float32}
    swatch_border_width::Float32
    spacing::Float32                 # Gap between swatch and hex field
    hex_min_width::Float32
    hex_style::TextEditorStyle
    panel_width::Float32
    panel_height::Float32
    panel_padding::Float32
    panel_gap::Float32               # Gap between the swatch and the panel
    panel_background_color::Vec4{Float32}
    panel_border_color::Vec4{Float32}
    panel_border_width::Float32
    panel_corner_radius::Float32
    anti_aliasing_width::Float32
end

function ColorFieldStyle(;
    swatch_size::Real=20.0f0,
    swatch_corner_radius::Real=4.0f0,
    swatch_border_color::Vec4{Float32}=Vec4{Float32}(0.30f0, 0.30f0, 0.35f0, 1.0f0),
    swatch_border_width::Real=1.0f0,
    spacing::Real=6.0f0,
    hex_min_width::Real=90.0f0,
    hex_style::TextEditorStyle=TextBoxStyle(border_width=1.0f0),
    panel_width::Real=220.0f0,
    panel_height::Real=200.0f0,
    panel_padding::Real=10.0f0,
    panel_gap::Real=4.0f0,
    panel_background_color::Vec4{Float32}=Vec4{Float32}(0.16f0, 0.16f0, 0.19f0, 1.0f0),
    panel_border_color::Vec4{Float32}=Vec4{Float32}(0.32f0, 0.32f0, 0.38f0, 1.0f0),
    panel_border_width::Real=1.0f0,
    panel_corner_radius::Real=6.0f0,
    anti_aliasing_width::Real=1.5f0
)
    return ColorFieldStyle(
        Float32(swatch_size), Float32(swatch_corner_radius), swatch_border_color, Float32(swatch_border_width),
        Float32(spacing), Float32(hex_min_width), hex_style,
        Float32(panel_width), Float32(panel_height), Float32(panel_padding), Float32(panel_gap),
        panel_background_color, panel_border_color, Float32(panel_border_width), Float32(panel_corner_radius),
        Float32(anti_aliasing_width)
    )
end

"""
    ColorFieldStyle(style; kwargs...)

Copy-constructor: rebuild with selected fields replaced.
"""
function ColorFieldStyle(style::ColorFieldStyle;
    swatch_size=style.swatch_size,
    swatch_corner_radius=style.swatch_corner_radius,
    swatch_border_color=style.swatch_border_color,
    swatch_border_width=style.swatch_border_width,
    spacing=style.spacing,
    hex_min_width=style.hex_min_width,
    hex_style=style.hex_style,
    panel_width=style.panel_width,
    panel_height=style.panel_height,
    panel_padding=style.panel_padding,
    panel_gap=style.panel_gap,
    panel_background_color=style.panel_background_color,
    panel_border_color=style.panel_border_color,
    panel_border_width=style.panel_border_width,
    panel_corner_radius=style.panel_corner_radius,
    anti_aliasing_width=style.anti_aliasing_width
)
    return ColorFieldStyle(;
        swatch_size=swatch_size, swatch_corner_radius=swatch_corner_radius,
        swatch_border_color=swatch_border_color, swatch_border_width=swatch_border_width,
        spacing=spacing, hex_min_width=hex_min_width, hex_style=hex_style,
        panel_width=panel_width, panel_height=panel_height, panel_padding=panel_padding,
        panel_gap=panel_gap, panel_background_color=panel_background_color,
        panel_border_color=panel_border_color, panel_border_width=panel_border_width,
        panel_corner_radius=panel_corner_radius, anti_aliasing_width=anti_aliasing_width
    )
end
