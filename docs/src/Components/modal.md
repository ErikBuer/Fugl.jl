# Modal

A draggable overlay component that displays content on top of background content with a semi-transparent overlay.

It defaults to the center of the parent area, but can be placed anywhere, by using the `offset_x` `offset_y` state varaibles.


``` @example ModalExample
using Fugl
using Main.DocsPalette

# Modal state for position tracking (nothing = centered)
modal_state = Ref(ModalState(
    offset_x=nothing,
    offset_y=nothing
))

# Button interaction state
button_state = Ref(InteractionState())

function MyApp()
    return Container(
        Modal(
            Card(
                "Background Content",
                Fugl.TextLabel("This content is behind the modal overlay.", style=demo_text()),
                style=demo_card(),
                title_style=demo_title()
            ),
            Card(
                "Draggable Modal",
                IntrinsicColumn([
                        Fugl.TextLabel("This is a draggable modal overlay.", style=demo_text()),
                        Fugl.TextLabel("Click and drag the modal to move it around.", style=demo_text()),
                        IntrinsicHeight(
                            TextButton(
                                "Reset Position";
                                on_click=() -> begin
                                    modal_state[] = ModalState(
                                        offset_x=nothing,
                                        offset_y=nothing
                                    )
                                end,
                                text_style=demo_text(),
                                container_style=demo_button(),
                                hover_style=demo_button_hover(),
                                pressed_style=demo_button_pressed(),
                                interaction_state=button_state[],
                                on_interaction_state_change=(new_state) -> button_state[] = new_state
                            )
                        )
                    ], spacing=12.0f0),
                style=demo_card(border_width=2.0f0, padding=16.0f0, corner_radius=8.0f0),
                title_style=demo_title()
            ),
            child_width=350.0f0,
            child_height=200.0f0,
            state=modal_state[],
            style=demo_modal(),
            on_state_change=(new_state) -> modal_state[] = new_state,
            on_click_outside=() -> println("Clicked outside the modal!")
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "modal.svg", 800, 640);
nothing #hide
```

![Modal](modal.svg)
