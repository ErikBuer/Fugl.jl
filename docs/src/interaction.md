# User interaction

User interaction is handled for each component via a `detect_click` method. This method can handle both cursor and keyboard interaction.

## Mouse Interaction Rules

Mouse interactions aims to follow these rules to ensure consistent behavior:

- **Mouse down** - `on_mouse_down` Button pressed (fires when button is first pressed)
- **Mouse up** - `on_mouse_up` Button released over the component
- **Click event** - `on_click` Fires only if both down and up occurred on the same element

## Hooks

The components then handle these and have various hooks that chan be used, such as `on_click`.

``` @example InteractionExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container( on_click=() -> println("Clicked"), style=demo_page() )
end
nothing #hide
```

``` @example TextButtonExample
using Fugl
using Main.DocsPalette

function MyApp()
    Container(
        TextButton("Some Text", on_click=() -> println("Clicked")),
        style=demo_page()
    )
end
nothing #hide
```

`detect_click` is called on all components being rendered in a frame.

## KeyListener

To add key listeners without creating a custom component, use the `KeyListener` component.

``` @example KeyListenerBasic
using Fugl
using Main.DocsPalette

message = Ref("Press 'A' to trigger the callback")

function MyApp()
    Container(
        KeyListener(
            Container(
                Fugl.TextLabel(message[], style=demo_text(size_points=16)),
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

screenshot(MyApp, "keylistener_basic_interaction.svg", 400, 200);
nothing #hide
```

![KeyListener Basic](keylistener_basic_interaction.svg)

## Defining callbacks

Components store their callbacks as fixed-signature `Callback`s rather than
type-erased `Function` fields:

```julia
TextButton("Save", on_click=() -> save_file())
CheckBox(state[], on_change=(new_value) -> state[] = new_value)
```

Each callback's signature is fixed when the view is built, so calling it is a call the
compiler can see. That is what lets an application be compiled ahead of time with
`juliac --trim`: a callback stored as a plain `Function` would be a call on a value whose
type is only known at run time.
