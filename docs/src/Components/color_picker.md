# Color Picker

```@example ColorPicker
using Fugl
using Main.DocsPalette

picker_state = Ref(ColorPickerState(PRIMARY))

function MyApp()
    Container(
        ColorPicker(picker_state[]; style=demo_color_picker(), on_state_change=(s) -> picker_state[] = s),
        style=demo_page()
    )
end

screenshot(MyApp, "color_picker.svg", 320, 320);
nothing #hide
```

![Color Picker](color_picker.svg)

## Color Field

A swatch and its hex value. Clicking the swatch opens the picker.

```@example ColorPicker
field_state = Ref(ColorFieldState(SECONDARY))

function MyApp()
    Container(
        IntrinsicHeight(
            ColorField(field_state[];
                style=demo_color_field(),
                picker_style=demo_color_picker(),
                on_state_change=(s) -> field_state[] = s,
                on_change=(color) -> println(color))
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "color_field.svg", 320, 80);
nothing #hide
```

![Color Field](color_field.svg)
