# Popup Menu

A menu its owner opens, usually where the user right-clicked (`open_popup_menu(input_state)`).

```@example PopupMenu
using Fugl
using Main.DocsPalette

menu_state = Ref(PopupMenuState(is_open=true, anchor_x=295.0f0, anchor_y=30.0f0))

function MyApp()
    PopupMenu(
        Container(Fugl.TextLabel("Right-click area", style=demo_text()), style=demo_page()),
        ["Cut", "Copy", "Paste", "Delete"],
        width=95.0f0,
        style=demo_menu(),
        state=menu_state[],
        on_state_change=(s) -> menu_state[] = s,
        on_select=(index) -> println("Selected option ", index)
    )
end

screenshot(MyApp, "popup_menu.svg", 400, 220);
nothing #hide
```

![Popup Menu](popup_menu.svg)
