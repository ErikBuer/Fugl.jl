struct PopupMenuState
    is_open::Bool
    anchor_x::Float32  # window points; the panel's top-left corner, kept inside the window
    anchor_y::Float32
    menu::FloatingMenuState
end

function PopupMenuState(;
    is_open::Bool=false,
    anchor_x::Float32=0.0f0,
    anchor_y::Float32=0.0f0,
    menu::FloatingMenuState=FloatingMenuState()
)
    return PopupMenuState(is_open, anchor_x, anchor_y, menu)
end

function PopupMenuState(state::PopupMenuState;
    is_open=state.is_open,
    anchor_x=state.anchor_x,
    anchor_y=state.anchor_y,
    menu=state.menu
)
    return PopupMenuState(is_open, anchor_x, anchor_y, menu)
end

"""
    open_popup_menu(input_state::InputState)::PopupMenuState

An open `PopupMenu` with its top-left corner at the cursor — where a menu opened by a click
appears in every desktop program.
"""
open_popup_menu(input_state::InputState)::PopupMenuState =
    PopupMenuState(is_open=true, anchor_x=input_state.x, anchor_y=input_state.y)
