# TextField

The TextField component provides single-line text input with optional length limiting. It's designed for typical form inputs and automatically removes newlines to keep content on one line.

``` @example TextFieldExample
using Fugl
using Main.DocsPalette

function MyApp()
    # Store EditorState for different fields
    name_state = Ref(EditorState("John Doe"))
    email_state = Ref(EditorState("user@example.com"))
    phone_state = Ref(EditorState("555-1234"))

    # Styles
    container_style = ContainerStyle(
        background_color = SURFACE,
        border_color = BORDER,
        border_width = 1.0f0,
        corner_radius = 8.0f0
    )

    label_style = TextStyle(
        color = TEXT,
        size_points = 16
    )

    card_style = ContainerStyle(
        background_color = SURFACE,
        border_color = BORDER,
        border_width = 1.0f0,
        corner_radius = 8.0f0
    )

    card_title_style = TextStyle(
        color = TEXT,
        size_points = 16
    )

    field_style = TextBoxStyle(
        text_style = TextStyle(color = TEXT, size_points = 14),
        background_color_focused = RAISED,
        background_color_unfocused = RAISED,
        border_color = PRIMARY_LIGHT,
        border_width = 1.5f0,
        corner_radius = 6.0f0
    )

    return Container(
        Container(
            IntrinsicColumn([
                Card(
                    "Full Name",
                    TextField(
                        name_state[];
                        style=field_style,
                        on_state_change=(new_state) -> name_state[] = new_state,
                        on_change=(new_text) -> println("Name changed to: '", new_text, "'")
                    ),
                    style=card_style,
                    title_style=card_title_style
                ),
                Card(
                    "Email (max 30 chars)",
                    TextField(
                        email_state[];
                        max_length=30,
                        style=field_style,
                        on_state_change=(new_state) -> email_state[] = new_state,
                        on_change=(new_text) -> println("Email changed to: '", new_text, "' (length: ", length(new_text), ")")
                    ),
                    style=card_style,
                    title_style=card_title_style
                ),
                Card(
                    "Phone (max 15 chars)",
                    TextField(
                        phone_state[];
                        max_length=15,
                        style=field_style,
                        on_state_change=(new_state) -> phone_state[] = new_state,
                        on_change=(new_text) -> println("Phone changed to: '", new_text, "' (length: ", length(new_text), ")")
                    ),
                    style=card_style,
                    title_style=card_title_style
                ),
                Container(
                    IntrinsicColumn([
                        IntrinsicHeight(Fugl.TextLabel("Current Values:", style=TextStyle(size_points=16, color=TEXT))),
                        IntrinsicHeight(Fugl.TextLabel("Name: \"$(name_state[].text)\"", style=TextStyle(size_points=14, color=TEXT))),
                        IntrinsicHeight(Fugl.TextLabel("Email: \"$(email_state[].text)\" ($(length(email_state[].text)) chars)", style=TextStyle(size_points=14, color=TEXT))),
                        IntrinsicHeight(Fugl.TextLabel("Phone: \"$(phone_state[].text)\" ($(length(phone_state[].text)) chars)", style=TextStyle(size_points=14, color=TEXT))),
                    ], spacing=5.0),
                    style=container_style
                )
            ], spacing=5.0),
            style=ContainerStyle(
                background_color=BACKGROUND,
                padding=5.0f0
            )
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "textField.svg", 812, 540);
nothing #hide
```

![TextField](textField.svg)

## Focus and Blur Events

TextField supports `on_focus` and `on_blur` callbacks for handling focus changes.
This is useful to avoid doing bigger processing tasks for each letter change.

``` @example TextFieldFocusBlur
using Fugl
using Main.DocsPalette

status = Ref("Field is unfocused")
text_state = Ref(EditorState("Click to focus"))

function MyApp()
    return Container(
        Container(
            IntrinsicColumn([
                Fugl.TextLabel("Status: $(status[])", style=TextStyle(size_points=14, color=PRIMARY_LIGHT)),
                TextField(
                    text_state[];
                    on_state_change=(new_state) -> text_state[] = new_state,
                    on_focus=() -> status[] = "Field is focused!",
                    on_blur=() -> status[] = "Field lost focus",
                    style=demo_text_field()
                )
            ], spacing=10.0f0),
            style=ContainerStyle(padding=20.0f0, background_color=SURFACE)
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "textfield_focus_blur.svg", 812, 160);
nothing #hide
```

![TextField Focus Blur](textfield_focus_blur.svg)
