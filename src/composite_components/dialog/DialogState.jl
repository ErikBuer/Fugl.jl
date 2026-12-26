"""
What a pointer press on a dialog's frame started: nothing, moving it by its title bar, pressing its
close button, or resizing it by one of its corners or sides.
"""
@enum DialogGesture begin
    NoDialogGesture
    MoveDialog
    PressCloseButton
    ResizeTopLeft
    ResizeTopRight
    ResizeBottomLeft
    ResizeBottomRight
    ResizeLeft
    ResizeRight
    ResizeTop
    ResizeBottom
end

# Which edges of the frame a resize moves; the others stay where they were.
resizes_left(gesture::DialogGesture) = gesture in (ResizeTopLeft, ResizeBottomLeft, ResizeLeft)
resizes_right(gesture::DialogGesture) = gesture in (ResizeTopRight, ResizeBottomRight, ResizeRight)
resizes_top(gesture::DialogGesture) = gesture in (ResizeTopLeft, ResizeTopRight, ResizeTop)
resizes_bottom(gesture::DialogGesture) = gesture in (ResizeBottomLeft, ResizeBottomRight, ResizeBottom)

"""
Where a `Dialog` sits, how large it is, and the gesture in progress.

`offset_x`/`offset_y` are from the parent's top-left corner, `nothing` to centre; `width`/`height`
are `nothing` for the size the dialog was given. A move or a resize is *anchored*: the pointer and
the dialog's rectangle at the press are kept (`press_x`, `press_y`, `press_rect`), and every frame
of the drag places the dialog from the pointer's total travel since then — adding each frame's
delta instead re-reads the value it is integrating, and clamping at an edge would then lose travel.

While `maximized` the dialog fills its parent, and the offset and size are what it goes back to.
`expansion` is how far it is drawn between the two, 0 at its own place and 1 filling the parent: a
part of the way rather than a rectangle, so the parent may be resized and the dialog dragged while it
moves. Setting `maximized` alone moves it there at once; `toggle_dialog_maximized` animates.
"""
struct DialogState
    offset_x::Union{Nothing,Float32}
    offset_y::Union{Nothing,Float32}
    width::Union{Nothing,Float32}
    height::Union{Nothing,Float32}
    maximized::Bool                 # Fills the parent; the four above are kept for when it is restored
    expansion::Transition{Float32}
    gesture::DialogGesture
    press_x::Float32
    press_y::Float32
    press_rect::NTuple{4,Float32}   # (offset_x, offset_y, width, height) at the press
end

function DialogState(;
    offset_x::Union{Nothing,Real}=nothing,
    offset_y::Union{Nothing,Real}=nothing,
    width::Union{Nothing,Real}=nothing,
    height::Union{Nothing,Real}=nothing,
    maximized::Bool=false,
    expansion::Transition{Float32}=dialog_expansion(maximized),
    gesture::DialogGesture=NoDialogGesture,
    press_x::Real=0.0f0,
    press_y::Real=0.0f0,
    press_rect::NTuple{4,<:Real}=(0.0f0, 0.0f0, 0.0f0, 0.0f0)
)
    return DialogState(
        optional_float32(offset_x), optional_float32(offset_y),
        optional_float32(width), optional_float32(height),
        maximized, expansion, gesture, Float32(press_x), Float32(press_y), Float32.(press_rect)
    )
end

function DialogState(state::DialogState;
    offset_x=state.offset_x,
    offset_y=state.offset_y,
    width=state.width,
    height=state.height,
    maximized=state.maximized,
    expansion=maximized == state.maximized ? state.expansion : dialog_expansion(maximized),
    gesture=state.gesture,
    press_x=state.press_x,
    press_y=state.press_y,
    press_rect=state.press_rect
)
    return DialogState(; offset_x, offset_y, width, height, maximized, expansion, gesture, press_x, press_y, press_rect)
end

"""The expansion of a dialog at rest."""
dialog_expansion(maximized::Bool) = Transition(maximized ? 1.0f0 : 0.0f0)

"""
    toggle_dialog_maximized(state; duration) -> DialogState

The dialog on its way to filling its parent, or back, over `duration` seconds from where it is now.
"""
function toggle_dialog_maximized(state::DialogState; duration::Real)::DialogState
    maximized = !state.maximized
    expansion = retarget(state.expansion, maximized ? 1.0f0 : 0.0f0; duration)
    return DialogState(state; maximized, expansion)
end

optional_float32(::Nothing) = nothing
optional_float32(value::Real) = Float32(value)

"""The same dialog at its given size, keeping where it was moved to — for when it shows something else."""
dialog_at_default_size(state::DialogState) =
    DialogState(state; width=nothing, height=nothing, maximized=false, expansion=dialog_expansion(false), gesture=NoDialogGesture)
