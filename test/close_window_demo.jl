using Fugl

# The docs examples' palette, so this demo looks like the example in docs/src/running_apps.md.
include(joinpath(@__DIR__, "..", "docs", "src", "palette.jl"))
using .DocsPalette

# Data entry in a window, handed back to the REPL when the window closes.
#
# `close_window!()` closes only the window: `Fugl.run` returns, Julia keeps running, and the state
# held in these `Ref`s (outside the UI function) still holds what was typed.

name_state = Ref(EditorState("Ada Lovelace"))
email_state = Ref(EditorState("ada@example.com"))
cancelled = Ref(false)

# A button clicks only with an interaction state: the press and the release are separate frames.
done_interaction = Ref(InteractionState())
cancel_interaction = Ref(InteractionState())

function form_button(label, interaction, on_click)
    TextButton(label;
        on_click=on_click,
        text_style=demo_text(size_points=14),
        container_style=demo_button(),
        hover_style=demo_button_hover(),
        pressed_style=demo_button_pressed(),
        interaction_state=interaction[],
        on_interaction_state_change=(s) -> interaction[] = s
    )
end

function MyApp()
    Container(
        IntrinsicColumn([
            Card("Name",
                TextField(name_state[]; style=demo_text_field(),
                    on_state_change=(s) -> name_state[] = s),
                style=demo_card(), title_style=demo_title()),
            Card("Email",
                TextField(email_state[]; style=demo_text_field(),
                    on_state_change=(s) -> email_state[] = s),
                style=demo_card(), title_style=demo_title()),
            IntrinsicRow([
                form_button("Cancel", cancel_interaction, () -> (cancelled[] = true; close_window!())),
                form_button("Done", done_interaction, close_window!),
            ], spacing=10.0),
        ], spacing=10.0),
        style=demo_page()
    )
end

Fugl.run(MyApp, title="Close Window Demo", window_width_points=420, window_height_points=300)

# `run` has returned: the window is gone, the REPL is still here.
if cancelled[]
    println("Cancelled.")
else
    println("Name:  ", name_state[].text)
    println("Email: ", email_state[].text)
end
