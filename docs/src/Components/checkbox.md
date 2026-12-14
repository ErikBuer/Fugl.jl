# CheckBox

The `CheckBox` component provides a boolean input control with an optional text label. It supports user-managed state through callbacks and offers comprehensive styling options.

The CheckBox requires user-managed state using a `Ref{Bool}` and provides callbacks for state changes.

```@example CheckBox
using Fugl
using Main.DocsPalette

# Checkbox states
checkbox_state = Ref(false)
checkbox_state2 = Ref(true)

checkbox_style = CheckBoxStyle(
    size=18.0f0,
    background_color=RAISED,
    background_color_checked=PRIMARY,
    border_color=PRIMARY_LIGHT,
    border_width=1.0f0,
    check_color=TEXT,
    corner_radius=3.0f0,
    padding=2.0f0,
    label_style=demo_text(size_points=14)
)

function MyApp()
    Card(
        "CheckBox Demo",
        Column(
            CheckBox(
                checkbox_state[];
                label="Enable feature",
                style=checkbox_style,
                on_change=(new_value) -> begin
                    checkbox_state[] = new_value
                    println("Checkbox is now: $(new_value)")
                end
            ),
            CheckBox(
                checkbox_state2[];
                label="Use advanced settings",
                style=checkbox_style,
                on_change=(new_value) -> begin
                    checkbox_state2[] = new_value
                    println("Checkbox 2 is now: $(new_value)")
                end
            )
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "checkbox.svg", 400, 120);
nothing #hide
```

![CheckBox](checkbox.svg)
