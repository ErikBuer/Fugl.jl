using Fugl
using Fugl: TextButton

# Two ways to use the picker, side by side:
#  - `ColorField`: the compact form control — a swatch plus a hex field, picker opens on click.
#  - `ColorPicker`: the picker itself, embedded permanently in a panel.
#
# Both edit their own state; the preview card at the bottom reads whichever was touched last.

color_field_state = Ref(ColorFieldState(Vec4f(0.20, 0.55, 0.90, 1.0)))
inline_picker_state = Ref(ColorPickerState(Vec4f(0.95, 0.65, 0.25, 1.0)))
last_changed = Ref("ColorField")

dark_text = TextStyle(color=Vec4f(0.90, 0.90, 0.95, 1.0))
label_text = TextStyle(size_points=13, color=Vec4f(0.62, 0.62, 0.70, 1.0))
title_text = TextStyle(size_points=18, color=Vec4f(0.90, 0.90, 0.95, 1.0))

card_style = ContainerStyle(
    background_color=Vec4f(0.12, 0.12, 0.15, 1.0),
    border_color=Vec4f(0.22, 0.22, 0.27, 1.0),
    border_width=1.5f0,
    padding=14.0f0,
    corner_radius=6.0f0
)

hex_style = TextBoxStyle(
    border_width=1.0f0,
    background_color_unfocused=Vec4f(0.16, 0.16, 0.20, 1.0),
    background_color_focused=Vec4f(0.20, 0.20, 0.25, 1.0),
    border_color=Vec4f(0.30, 0.30, 0.36, 1.0),
    text_style=TextStyle(size_points=14, color=Vec4f(0.88, 0.88, 0.93, 1.0))
)

field_style = ColorFieldStyle(
    swatch_size=22.0f0,
    hex_style=hex_style,
    panel_width=230.0f0,
    panel_height=210.0f0
)

"""
The color currently selected, whichever control produced it.
"""
selected_color() = last_changed[] == "ColorField" ?
                   current_color(color_field_state[]) : current_color(inline_picker_state[])

function ColorPickerDemo()
    color = selected_color()

    field_column = Card(
        "ColorField (click the swatch)",
        IntrinsicColumn([
                TextLabel("A swatch + hex field. The picker opens in a floating panel."; style=label_text),
                IntrinsicHeight(
                    ColorField(
                        color_field_state[];
                        style=field_style,
                        on_state_change=(new_state) -> color_field_state[] = new_state,
                        on_change=(_) -> last_changed[] = "ColorField"
                    )
                ),
                TextLabel("Type a hex value (#RGB, #RRGGBB or #RRGGBBAA) and press Enter."; style=label_text),
            ], spacing=10.0f0),
        style=card_style,
        title_style=title_text
    )

    inline_column = Card(
        "ColorPicker (embedded)",
        IntrinsicColumn([
                TextLabel("Click or drag inside the gradient, hue strip, or alpha strip."; style=label_text),
                ColorPicker(
                    inline_picker_state[];
                    on_state_change=(new_state) -> inline_picker_state[] = new_state,
                    on_change=(_) -> last_changed[] = "ColorPicker"
                ),
            ], spacing=10.0f0),
        style=card_style,
        title_style=title_text
    )

    hue, saturation, value, alpha = hsv_from_color(color)
    preview = Card(
        "Selected",
        Row([
                FixedSize(
                    Container(style=ContainerStyle(background_color=color, border_color=Vec4f(0.35, 0.35, 0.40, 1.0), border_width=1.0f0, corner_radius=4.0f0)),
                    80.0f0, 40.0f0
                ),
                IntrinsicColumn([
                        TextLabel("$(color_to_hex(color; include_alpha=true))  (from $(last_changed[]))"; style=dark_text),
                        TextLabel("H $(round(hue, digits=1))°   S $(round(saturation, digits=3))   V $(round(value, digits=3))   A $(round(alpha, digits=3))"; style=label_text),
                    ], spacing=6.0f0),
            ], spacing=14.0f0),
        style=card_style,
        title_style=title_text
    )

    # Plain Row/Column with a fixed-height footer rather than the Intrinsic* wrappers: a `Card`
    # cannot be measured (its separator line has no intrinsic width), so anything that asks its
    # children for a natural size has to stay outside the cards.
    return Container(
        Column([
                Row([field_column, inline_column], spacing=14.0f0),
                FixedHeight(preview, 110.0f0),
            ], spacing=14.0f0),
        style=ContainerStyle(background_color=Vec4f(0.07, 0.07, 0.09, 1.0), padding=16.0f0)
    )
end

Fugl.run(ColorPickerDemo; title="Color Picker Demo", window_width_points=760, window_height_points=560)
