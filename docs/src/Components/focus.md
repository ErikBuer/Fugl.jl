# Focus

Focus wraps another component to manage keyboard focus state.

Child may have focus dependent behaviour, such as `KeyListener`. It only triggers callbacks when in focus.

## Basic Focus Example

``` @example FocusBasic
using Fugl
using Main.DocsPalette

message = Ref("Click the area to focus, then press 'A'")
is_focused = Ref(false)

function MyApp()
    # Create content with visual focus feedback
    content = Container(
        Fugl.TextLabel(message[], style=TextStyle(size_points=16, color=TEXT)),
        style=ContainerStyle(
            background_color=is_focused[] ? RAISED : SURFACE,
            border_color=is_focused[] ? PRIMARY_LIGHT : BORDER,
            border_width=is_focused[] ? 2.0f0 : 1.0f0,
            padding=20.0f0,
            corner_radius=8.0f0
        )
    )

    # Add keyboard listener
    key_listener = KeyListener(
        content,
        Fugl.GLFW.KEY_A,
        () -> message[] = "You pressed 'A'!"
    )

    # Wrap with Focus to enable focus management
    return Container(
        Focus(
            key_listener;
            is_focused=is_focused[],
            on_focus_change=(focused) -> begin
                is_focused[] = focused
                if focused
                    message[] = "Focused! Press 'A' to test"
                else
                    message[] = "Click the area to focus"
                end
            end
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "focus_basic.svg", 400, 240);
nothing #hide
```

![Focus Basic](focus_basic.svg)

## Focus with Multiple Keys Example

``` @example FocusMultiple
using Fugl
using Main.DocsPalette

status = Ref("Click to focus, then try key combinations")
is_focused = Ref(false)

function MyApp()
    # Define multiple key bindings
    key_bindings = Tuple{Fugl.GLFW.Key,Union{Nothing,Int32},Function}[
        (Fugl.GLFW.KEY_A, nothing, () -> status[] = "A key pressed"),
        (Fugl.GLFW.KEY_S, Fugl.GLFW.MOD_CONTROL, () -> status[] = "Ctrl+S: Save"),
        (Fugl.GLFW.KEY_ESCAPE, nothing, () -> status[] = "Escape pressed")
    ]

    # Create content area
    content = Container(
        IntrinsicColumn([
            Fugl.TextLabel("Focused Area", style=TextStyle(size_points=16, color=TEXT)),
            Fugl.TextLabel("Try: A, Ctrl+S, Escape", style=TextStyle(size_points=12, color=TEXT)),
            Fugl.TextLabel(status[], style=TextStyle(size_points=14, color=TEXT))
        ], spacing=8.0f0),
        style=ContainerStyle(
            background_color=is_focused[] ? RAISED : SURFACE,
            border_color=is_focused[] ? PRIMARY_LIGHT : BORDER,
            border_width=is_focused[] ? 2.0f0 : 1.0f0,
            padding=15.0f0,
            corner_radius=6.0f0
        )
    )

    # Add multi-key listener
    key_listener = KeyListener(content, key_bindings)

    # Wrap with Focus component
    return Container(
        Focus(
            key_listener;
            is_focused=is_focused[],
            on_focus_change=(focused) -> begin
                is_focused[] = focused
                if focused
                    status[] = "Focused! Keys are active"
                else
                    status[] = "Click to focus, then try key combinations"
                end
            end
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "focus_multiple.svg", 500, 290);
nothing #hide
```

![Focus Multiple](focus_multiple.svg)

## Focus with Separate on_focus and on_blur Callbacks

``` @example FocusCallbacks
using Fugl
using Main.DocsPalette

message = Ref("Click the area to see focus/blur callbacks")
focus_count = Ref(0)
blur_count = Ref(0)
is_focused = Ref(false)

function MyApp()
    # Create content area
    content = Container(
        IntrinsicColumn([
            Fugl.TextLabel(message[], style=TextStyle(size_points=14, color=TEXT)),
            Fugl.TextLabel("Focused: $(focus_count[]) times", style=TextStyle(size_points=12, color=TEXT)),
            Fugl.TextLabel("Blurred: $(blur_count[]) times", style=TextStyle(size_points=12, color=TEXT))
        ], spacing=8.0f0),
        style=ContainerStyle(
            background_color=is_focused[] ? RAISED : SURFACE,
            border_color=is_focused[] ? DANGER : BORDER,
            border_width=is_focused[] ? 2.0f0 : 1.0f0,
            padding=15.0f0,
            corner_radius=6.0f0
        )
    )

    # Add keyboard listener
    key_listener = KeyListener(
        content,
        Fugl.GLFW.KEY_SPACE,
        () -> message[] = "Spacebar pressed!"
    )

    # Wrap with Focus using separate callbacks
    return Container(
        Focus(
            key_listener;
            is_focused=is_focused[],
            on_focus_change=(focused) -> is_focused[] = focused,
            on_focus=() -> begin
                focus_count[] += 1
                message[] = "Focused! Press Space to test"
            end,
            on_blur=() -> begin
                blur_count[] += 1
                message[] = "Blurred! Click again to refocus"
            end
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "focus_callbacks.svg", 500, 240);
nothing #hide
```

![Focus Callbacks](focus_callbacks.svg)

## Focus Behavior

- **Gaining Focus**: Click inside the wrapped component
- **Losing Focus**: Click outside the wrapped component
- **Visual Feedback**: Use the `on_focus_change` callback to update visual styling
- **Keyboard Input**: Only works when the component has focus

### Available Callbacks

- `on_focus_change(focused::Bool)`: Called when focus state changes (focus gained or lost). Used to update state.
- `on_focus()`: Called specifically when focus is gained
- `on_blur()`: Called specifically when focus is lost

You can use either `on_focus_change` for general focus management, or `on_focus`/`on_blur` for more specific event handling.

The Focus component follows the single-purpose design principle - it only manages focus state and delegates all other functionality to its child component.
