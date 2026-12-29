# KeyListener

KeyListener wraps another component and triggers a callback when a specific key combination is pressed.
This allows adding keyboard shortcuts to any component.

## Basic Key Example

``` @example KeyListenerBasic
using Fugl
using Main.DocsPalette

message = Ref("Press 'A' to trigger the callback")

function MyApp()
    Container(
        KeyListener(
            Container(
                Fugl.TextLabel(message[], style=TextStyle(size_points=16, color=TEXT)),
                style=ContainerStyle(
                    padding=20.0f0,
                    background_color=SURFACE,
                    corner_radius=8.0f0
                )
            ),
            Fugl.GLFW.KEY_A,
            () -> message[] = "You pressed 'A'!"
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "keylistener_basic.svg", 400, 200);
nothing #hide
```

![KeyListener Basic](keylistener_basic.svg)

## Single Modifier Example

``` @example KeyListenerModifier
using Fugl
using Main.DocsPalette

message = Ref("Press 'Ctrl+S' to save")

function MyApp()
    Container(
        KeyListener(
            Container(
                Fugl.TextLabel(message[], style=TextStyle(size_points=16, color=TEXT)),
                style=ContainerStyle(
                    padding=20.0f0,
                    background_color=SURFACE,
                    corner_radius=8.0f0
                )
            ),
            Fugl.GLFW.KEY_S,
            Fugl.GLFW.MOD_CONTROL,
            () -> message[] = "File saved!"
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "keylistener_modifier.svg", 400, 200);
nothing #hide
```

![KeyListener Modifier](keylistener_modifier.svg)

## Multiple Modifiers Example

``` @example KeyListenerMultiple
using Fugl
using Main.DocsPalette

message = Ref("Press 'Ctrl+Shift+N' for new window")

function MyApp()
    Container(
        KeyListener(
            Container(
                Fugl.TextLabel(message[], style=TextStyle(size_points=16, color=TEXT)),
                style=ContainerStyle(
                    padding=20.0f0,
                    background_color=SURFACE,
                    corner_radius=8.0f0
                )
            ),
            Fugl.GLFW.KEY_N,
            Fugl.GLFW.MOD_CONTROL | Fugl.GLFW.MOD_SHIFT,  # Combine modifiers with bitwise OR
            () -> message[] = "New window opened!"
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "keylistener_multiple.svg", 400, 200);
nothing #hide
```

![KeyListener Multiple](keylistener_multiple.svg)

## Multiple Key Bindings Example

You can also define multiple key bindings in a single KeyListener using a vector of `KeyBinding`s. Each binding wraps its action at the action's own type, so a list of them trims (`juliac --trim`); a vector of `(key, modifiers, ::Function)` tuples still works but does not:

``` @example KeyListenerMultiple
using Fugl
using Main.DocsPalette

status = Ref("Ready - try various key combinations")

function MyApp()
    key_bindings = KeyBinding[
        KeyBinding(Fugl.GLFW.KEY_A, () -> status[] = "A key pressed"),
        KeyBinding(Fugl.GLFW.KEY_S, Fugl.GLFW.MOD_CONTROL, () -> status[] = "Ctrl+S: Save action"),
        KeyBinding(Fugl.GLFW.KEY_O, Fugl.GLFW.MOD_CONTROL, () -> status[] = "Ctrl+O: Open action"),
        KeyBinding(Fugl.GLFW.KEY_N, Fugl.GLFW.MOD_CONTROL | Fugl.GLFW.MOD_SHIFT, () -> status[] = "Ctrl+Shift+N: New window"),
        KeyBinding(Fugl.GLFW.KEY_ESCAPE, () -> status[] = "Escape pressed"),
    ]

    return Container(
        Container(
            KeyListener(
                Container(
                    IntrinsicColumn([
                        Fugl.TextLabel("Multi-Key Demo", style=TextStyle(size_points=16, color=TEXT)),
                        Fugl.TextLabel("Try: A, Ctrl+S, Ctrl+O, Ctrl+Shift+N, Escape", style=TextStyle(size_points=12, color=TEXT)),
                        Fugl.TextLabel(status[], style=TextStyle(size_points=14, color=PRIMARY_LIGHT))
                    ], spacing=8.0f0),
                    style=ContainerStyle(
                        padding=20.0f0,
                        background_color=SURFACE,
                        border_color=BORDER,
                        border_width=1.0f0,
                        corner_radius=8.0f0
                    )
                ),
                key_bindings
            )
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "keylistener_multibind.svg", 600, 240);
nothing #hide
```

![Multi-Key Bindings](keylistener_multibind.svg)

## Common Key Combinations

Here are some commonly used GLFW key constants and modifier combinations:

### Keys
- `GLFW.KEY_A` through `GLFW.KEY_Z` - Letter keys
- `GLFW.KEY_ENTER` - Enter key
- `GLFW.KEY_ESCAPE` - Escape key
- `GLFW.KEY_SPACE` - Spacebar
- `GLFW.KEY_F1` through `GLFW.KEY_F12` - Function keys

### Modifiers
- `GLFW.MOD_CONTROL` - Ctrl key
- `GLFW.MOD_SHIFT` - Shift key
- `GLFW.MOD_ALT` - Alt key
- `GLFW.MOD_SUPER` - Super/Cmd/Windows key

### Combining Modifiers
Use the bitwise OR operator (`|`) to combine multiple modifiers:
- `GLFW.MOD_CONTROL | GLFW.MOD_SHIFT` - Ctrl+Shift
- `GLFW.MOD_CONTROL | GLFW.MOD_ALT` - Ctrl+Alt
- `GLFW.MOD_CONTROL | GLFW.MOD_SHIFT | GLFW.MOD_ALT` - Ctrl+Shift+Alt
