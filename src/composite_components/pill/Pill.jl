"""
    Pill(text::String; style=pill_style, text_style=pill_text_style, horizontal_align=:center, vertical_align=:middle)

A small rounded-rectangle label view with text centered inside.

The requested `corner_radius` is clamped to what the pill geometry can actually take:
Fugl's rounded-rect shader offsets the SDF by `radius + border_width`, so a radius larger
than `min(width, height) / 2 - border_width` pushes every fragment outside the shape and
the pill renders as text only.
"""
function Pill(
    text::String;
    style::ContainerStyle=ContainerStyle(
        background_color=Vec4{Float32}(0.9f0, 0.9f0, 0.92f0, 1.0f0),
        border_color=Vec4{Float32}(0.6f0, 0.6f0, 0.65f0, 1.0f0),
        border_width=1.0f0,
        padding=6.0f0,
        corner_radius=999.0f0,
    ),
    text_style::TextStyle=TextStyle(size_points=14),
    horizontal_align::Symbol=:center,
    vertical_align::Symbol=:middle,
)
    font = get_font(text_style)
    # Memoized: a pill is *constructed* on every frame it is on screen, and the unmemoized
    # measurement re-rasterizes every glyph of the label through FreeType each time. A list of a
    # few dozen rows carrying pills spent more time re-measuring "DSP" than rendering the frame.
    text_width = Fugl.measure_word_width_memoized(font, text, text_style.size_points)
    horizontal_padding = 2.0f0 * style.padding
    vertical_padding = 2.0f0 * style.padding

    pill_width = text_width + horizontal_padding
    # Keep a stable pill height based on font size, then add vertical padding.
    line_height = Float32(text_style.size_points) * 1.3f0
    pill_height = line_height + vertical_padding

    max_radius = max(0.0f0, 0.5f0 * min(pill_width, pill_height) - style.border_width)
    pill_style = ContainerStyle(
        background_color=style.background_color,
        border_color=style.border_color,
        border_width=style.border_width,
        padding=style.padding,
        corner_radius=min(style.corner_radius, max_radius),
        anti_aliasing_width=style.anti_aliasing_width,
    )

    return FixedSize(
        BaseContainer(
            Fugl.TextLabel(
                text;
                style=text_style,
                horizontal_align=horizontal_align,
                vertical_align=vertical_align,
                wrap_text=false,
            );
            style=pill_style,
        ),
        pill_width,
        pill_height,
    )
end
