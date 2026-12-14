"""
A spinner beside the pointer: the busy pointer of a desktop.
"""
struct CursorSpinnerView <: AbstractView
    child::AbstractView
    active::Bool
    spinner::AbstractView
    offset::Point2f
end

"""
    CursorSpinner(child; active, spinner=Spinner(), offset=Point2f(10, 6))

`child`, with `spinner` drawn above and to the right of the pointer while `active` — the busy
pointer of a desktop, which says the application is working without taking the pointer away. The
spinner's lower left corner sits `offset` right of and above the pointer's hot spot, clear of the
arrow, which hangs down and to the right of it. It is drawn as an overlay, over everything, and
takes no clicks.
"""
CursorSpinner(child::AbstractView; active::Bool, spinner::AbstractView=Spinner(),
    offset::Point2f=Point2f(10.0f0, 6.0f0)) = CursorSpinnerView(child, active, spinner, offset)

measure(view::CursorSpinnerView)::Tuple{Float32,Float32} = measure(view.child)
measure_width(view::CursorSpinnerView, available_height::Float32)::Float32 = measure_width(view.child, available_height)
measure_height(view::CursorSpinnerView, available_width::Float32)::Float32 = measure_height(view.child, available_width)
preferred_width(view::CursorSpinnerView)::Bool = preferred_width(view.child)
preferred_height(view::CursorSpinnerView)::Bool = preferred_height(view.child)

"""
Where the spinner beside the pointer is drawn: `offset` up and right of `cursor_position`, kept
inside the window, so near the right or top edge it moves in rather than off.
"""
function cursor_spinner_rect(view::CursorSpinnerView, cursor_position::Point2f, window_size::Size)
    spinner_width, spinner_height = measure(view.spinner)
    spinner_x = clamp(cursor_position[1] + view.offset[1], 0.0f0, max(window_size.width - spinner_width, 0.0f0))
    spinner_y = clamp(cursor_position[2] - view.offset[2] - spinner_height, 0.0f0, max(window_size.height - spinner_height, 0.0f0))
    return spinner_x, spinner_y, spinner_width, spinner_height
end

function interpret_view(view::CursorSpinnerView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    interpret_view(view.child, x, y, width, height, projection_matrix, cursor_position, window_size)
    view.active || return nothing
    spinner_x, spinner_y, spinner_width, spinner_height = cursor_spinner_rect(view, cursor_position, window_size)
    add_overlay_function(() -> interpret_view(view.spinner, spinner_x, spinner_y, spinner_width, spinner_height,
        projection_matrix, cursor_position, window_size))
    return nothing
end

detect_click(view::CursorSpinnerView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing} =
    detect_click(view.child, input_state, x, y, width, height, parent_z)
