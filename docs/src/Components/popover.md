# Popover

Like a tooltip, but holding any view.

```@example Popover
using Fugl
using Main.DocsPalette

popover_state = Ref(PopoverState(is_visible=true))

function MyApp()
    Container(
        Popover(
            IntrinsicSize(TextButton("Hover me"; container_style=demo_button(), text_style=demo_text())),
            IntrinsicColumn([
                Fugl.TextLabel("Any view", style=demo_text()),
                CheckBox(true; label="Even controls", style=demo_checkbox()),
            ]),
            popover_width=180, popover_height=90,
            position=:right,
            style=demo_popover(),
            state=popover_state[],
            on_state_change=(s) -> popover_state[] = s
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "popover.svg", 400, 200);
nothing #hide
```

![Popover](popover.svg)
