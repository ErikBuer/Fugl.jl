# TextBox

``` @example TextBoxExample
using Fugl
using Fugl: Text
using Main.DocsPalette

text_box_state = Ref(EditorState("Enter your text here..."))

text_box_style = TextBoxStyle(
    background_color_unfocused=RAISED,
    background_color_focused=RAISED,
    border_color=BORDER,
    border_color_focused=PRIMARY_LIGHT,
    border_width=1.5f0,
    corner_radius=6.0f0,
    padding=12.0f0,
    cursor_color=TEXT,
    selection_color=with_alpha(PRIMARY, 0.6),
    text_style=TextStyle(color=TEXT, size_points=16)
)

function MyApp()
    Card(
        "Text Box:",
        TextBox(
            text_box_state[];
            style=text_box_style,
            on_state_change=(new_state) -> text_box_state[] = new_state,
            on_change=(new_text) -> println("Optional hook. Text is now: ", new_text[1:min(20, length(new_text))], "...")
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "textBox.svg", 812, 400);
nothing #hide
```

![Text Box](textBox.svg)

## Focus and Blur Events

``` @example FocusBlurTextBoxExample
using Fugl
using Main.DocsPalette

focus_state = Ref("No focus events yet")
text_box_state = Ref(EditorState("Click me to see focus events"))

function MyApp()
    Card(
        focus_state[],
        TextBox(
            text_box_state[];
            style=demo_text_field(),
            on_state_change=(new_state) -> text_box_state[] = new_state,
            on_focus=() -> focus_state[] = "TextBox gained focus! 🎯",
            on_blur=() -> focus_state[] = "TextBox lost focus 😔"
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "textBoxFocusBlur.svg", 812, 300);
nothing #hide
```

![TextBox Focus/Blur Events](textBoxFocusBlur.svg)
