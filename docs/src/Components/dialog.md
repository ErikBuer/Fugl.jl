# Dialog

A window over the view behind it. Drag the title bar to move it, an edge or corner to resize it.
Double-click the title bar to fill the whole available space, and again to put it back.
`DialogStyle(maximize_duration=...)` sets how many seconds that takes, `0` for at once.

```@example Dialog
using Fugl
using Main.DocsPalette

dialog_state = Ref(DialogState())
show_dialog = Ref(true)

function MyApp()
    background = Container(Fugl.TextLabel("The application", style=demo_text()), style=demo_page())
    show_dialog[] || return background
    Dialog(
        background,
        Container(Fugl.TextLabel("Dialog content", style=demo_text()), style=demo_card()),
        title="Settings",
        child_width=300, child_height=150,
        style=demo_dialog(),
        state=dialog_state[],
        on_state_change=(s) -> dialog_state[] = s,
        on_close=() -> show_dialog[] = false
    )
end

screenshot(MyApp, "dialog.svg", 600, 350);
nothing #hide
```

![Dialog](dialog.svg)
