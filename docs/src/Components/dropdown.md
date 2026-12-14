# Dropdown

The `Dropdown` component provides a dropdown selection interface that allows users to choose from a list of options.
It follows the same immutable state management pattern as other Fugl components.

```@example Dropdown
using Fugl
using Main.DocsPalette

options = ["Small", "Medium", "Large", "Extra Large"]
dropdown_state = Ref(DropdownState(options; selected_index=2, is_open=true)) # force it open for demonstration

# Card style
card_style = ContainerStyle(
    background_color=SURFACE,
    border_color=BORDER,
    border_width=1.5f0,
    padding=12.0f0,
    corner_radius=6.0f0,
    anti_aliasing_width=1.0f0
)

# Title style
card_title_style = TextStyle(
    size_points=18,
    color=TEXT
)

# Dropdown style
dropdown_style = DropdownStyle(
    text_style=TextStyle(size_points=14, color=TEXT),
    background_color=RAISED,
    background_color_hover=BORDER,
    background_color_open=RAISED,
    border_color=BORDER,
    border_width=1.5f0,
    corner_radius=6.0f0,
    padding=12.0f0,
    arrow_color=TEXT,
    item_height_px=32.0f0,
    max_visible_items=3
)

function MyDarkApp()
    Card(
        "Dropdown example:",
        Dropdown(
            dropdown_state[];
            style=dropdown_style,
            on_state_change=(new_state) -> dropdown_state[] = new_state,
            on_select=(value, index) -> println("Dark selected: $value (index: $index)")
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyDarkApp, "dropdown.svg", 812, 400);
nothing #hide
```

![Dropdown](dropdown.svg)

## IntrinsicColumn with Multiple Dropdowns

```@example Dropdown
# Initialize states for multiple dropdowns
size_options = ["Small", "Medium", "Large", "Extra Large"]
color_options = ["Red", "Green", "Blue", "Yellow", "Purple"]

size_dropdown_state = Ref(DropdownState(size_options; selected_index=2))
color_dropdown_state = Ref(DropdownState(color_options; selected_index=1))



function MyColumnApp()
    Card(
        "Multiple Dropdowns in IntrinsicColumn:",
        IntrinsicColumn([
            Dropdown(
                size_dropdown_state[];
                style=dropdown_style,
                placeholder_text="Select size...",
                on_state_change=(new_state) -> size_dropdown_state[] = new_state,
                on_select=(value, index) -> println("Size selected: $value")
            ),
            Dropdown(
                color_dropdown_state[];
                style=dropdown_style,
                placeholder_text="Select color...",
                on_state_change=(new_state) -> color_dropdown_state[] = new_state,
                on_select=(value, index) -> println("Color selected: $value")
            )
        ], spacing=8.0f0),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyColumnApp, "dark_dropdown_column.svg", 812, 400);
nothing #hide
```

![Dark Dropdown Column](dark_dropdown_column.svg)
