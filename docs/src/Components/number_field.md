# NumberField

The NumberField component provides type-safe numeric input with automatic parsing and validation. It extends the TextBox functionality to handle numeric types like `Int`, `Float32`, `Float64`, etc.

``` @example NumberFieldExample
using Fugl
using Main.DocsPalette

function MyApp()
    # Store EditorState instead of values
    int_state = Ref(EditorState("42"))
    float_state = Ref(EditorState("123.45"))

    Card(
        "NumberField Demo - Type Casting",
        IntrinsicColumn([
            IntrinsicHeight(Fugl.TextLabel("Integer Field:", style=demo_text(), horizontal_align=:left)),
            NumberField(
                int_state[];
                type=Int,
                on_state_change=(new_state) -> int_state[] = new_state,
                on_change=(new_value) -> println("Integer changed to: ", new_value, " (type: ", typeof(new_value), ")"),
                style=demo_text_field()
            ),
            IntrinsicHeight(Fugl.TextLabel("Float32 Field:", style=demo_text(), horizontal_align=:left)),
            NumberField(
                float_state[];
                type=Float32,
                on_state_change=(new_state) -> float_state[] = new_state,
                on_change=(new_value) -> println("Float32 changed to: ", new_value, " (type: ", typeof(new_value), ")"),
                style=demo_text_field()
            ),
            # Display current values - display the state text and parsed values
            IntrinsicHeight(Fugl.TextLabel("Integer: $(int_state[].text)", style=demo_muted_text(), horizontal_align=:left)),
            IntrinsicHeight(Fugl.TextLabel("Float32: $(float_state[].text)", style=demo_muted_text(), horizontal_align=:left)),
        ], spacing=8.0),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "numberField.svg", 812, 300);
nothing #hide
```

![Number Field](numberField.svg)

## Focus and Blur Events

NumberField supports `on_focus` and `on_blur` callbacks for handling focus changes.

This is useful to avoid doing bigger processing tasks for each value change.

``` @example NumberFieldFocusBlur
using Fugl
using Main.DocsPalette

status = Ref("Field is unfocused")
number_state = Ref(EditorState("3.14159"))

function MyApp()
    status_color = status[] == "Field is focused!" ? PRIMARY_LIGHT : SECONDARY

    Container(
        IntrinsicColumn([
            Fugl.TextLabel("Status: $(status[])", style=TextStyle(size_points=14, color=status_color)),
            NumberField(
                number_state[];
                type=Float64,
                style=demo_text_field(),
                on_state_change=(new_state) -> number_state[] = new_state,
                on_focus=() -> status[] = "Field is focused!",
                on_blur=() -> status[] = "Field lost focus"
            )
        ], spacing=10.0f0),
        style=demo_page()
    )
end

screenshot(MyApp, "numberfield_focus_blur.svg", 812, 120);
nothing #hide
```

![NumberField Focus Blur](numberfield_focus_blur.svg)
