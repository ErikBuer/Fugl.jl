# ContextMenu

The `ContextMenu` component wraps any child component with right-click context-menu support.

`FloatingMenuStyle` styles menu rows with plain `ContainerStyle`s — `item_style`, `hover_style`, and `pressed_style` — the same pattern `Container` itself uses (pressed takes priority over hover). The panel's own background/border/corner radius are separate top-level fields on `FloatingMenuStyle`. `ContextMenu`'s own `width` argument sets the popup's fixed width (independent of the child) — it isn't part of the style.

```@example ContextMenu
using Fugl
using Main.DocsPalette

options = ["Reset zoom", "Export PNG", "Copy data", "Toggle grid", "Delete"]

row(color) = ContainerStyle(
    background_color=color,
    border_color=Vec4f(0.0, 0.0, 0.0, 0.0),
    border_width=0.0f0,
    padding=10.0f0,
    corner_radius=6.0f0
)

menu_style = FloatingMenuStyle(
    text_style=demo_text(size_points=14),
    background_color=SURFACE,
    border_color=BORDER,
    border_width=1.5f0,
    corner_radius=10.0f0,
    item_style=row(Vec4f(0.0, 0.0, 0.0, 0.0)),
    hover_style=row(BORDER),
    pressed_style=row(PRIMARY),
    item_height_px=34.0f0,
    max_visible_items=5
)

# Force the menu open for demonstration purposes (normally `is_open` flips on right-click).
context_menu_state = Ref(ContextMenuState(is_open=true, anchor_x=20.0f0, anchor_y=60.0f0))

function MyApp()
    Card(
        "ContextMenu example:",
        ContextMenu(
            Container(Fugl.TextLabel("Right-click me", style=demo_text()), style=demo_button(padding=15.0f0)),
            options;
            style=menu_style,
            width=220.0f0,
            state=context_menu_state[],
            on_state_change=(new_state) -> context_menu_state[] = new_state,
            on_select=(idx) -> println("Selected: $(options[idx])")
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "context_menu.svg", 400, 300);
nothing #hide
```

![ContextMenu](context_menu.svg)
