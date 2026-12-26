using Fugl

# Move it by the title bar, resize it by a corner or a side, close it with the ✕, double-click
# the title bar to fill the window and again to put it back; the pointer changes over each.
dialog_state = Ref(DialogState())
dialog_open = Ref(true)
# A click is a press and a release on different frames, so the reopen area's state must persist.
background_state = Ref(InteractionState())

function MyApp()
    background = Container(TextLabel("Close the dialog, then click here to open it again");
        on_click=() -> dialog_open[] = true,
        interaction_state=background_state[],
        on_interaction_state_change=(new_state) -> background_state[] = new_state)
    dialog_open[] || return background

    return Dialog(
        background,
        Container(TextLabel("Dialog content fills whatever size the dialog is dragged to.")),
        title="A dialog",
        child_width=360.0f0,
        child_height=220.0f0,
        state=dialog_state[],
        style=DialogStyle(frame=ContainerStyle(background_color=Vec4f(0.95, 0.95, 0.95, 1.0),
            padding=10.0f0, corner_radius=8.0f0)),
        on_state_change=(new_state) -> dialog_state[] = new_state,
        on_close=() -> begin
            dialog_open[] = false
            dialog_state[] = dialog_at_default_size(dialog_state[])
        end
    )
end

Fugl.run(MyApp, title="Dialog Demo", window_width_points=900, window_height_points=600)
