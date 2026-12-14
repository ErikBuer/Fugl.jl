struct OutsetView <: AbstractView
    child::AbstractView
    left::Float32
    top::Float32
    right::Float32
    bottom::Float32
end

"""
    Outset(child; left=0, top=0, right=0, bottom=0)

Padding's opposite: lays its child out in a rectangle larger than its own by the given amounts on
each side, so the child draws past the space its parent gave it — a band reaching through a window's
padding to its frame. It measures as the child less those amounts, so a parent lays it out where the
child would have gone. Nothing clips what it draws, and its parent's neighbours are not moved: what
it reaches into must be empty. No amount is negative — drawing inside its space is `Padding`.
"""
function Outset(child::AbstractView; left::Real=0.0f0, top::Real=0.0f0, right::Real=0.0f0, bottom::Real=0.0f0)
    min(left, top, right, bottom) >= 0 ||
        throw(ArgumentError("Outset of ($left, $top, $right, $bottom): an outset is never negative; use Padding"))
    return OutsetView(child, Float32(left), Float32(top), Float32(right), Float32(bottom))
end

function measure(view::OutsetView)::Tuple{Float32,Float32}
    child_width, child_height = measure(view.child)
    return (max(0.0f0, child_width - view.left - view.right), max(0.0f0, child_height - view.top - view.bottom))
end

measure_width(view::OutsetView, available_height::Float32)::Float32 =
    max(0.0f0, measure_width(view.child, available_height + view.top + view.bottom) - view.left - view.right)

measure_height(view::OutsetView, available_width::Float32)::Float32 =
    max(0.0f0, measure_height(view.child, available_width + view.left + view.right) - view.top - view.bottom)

apply_layout(view::OutsetView, x::Float32, y::Float32, width::Float32, height::Float32) =
    (x - view.left, y - view.top, width + view.left + view.right, height + view.top + view.bottom)

function interpret_view(view::OutsetView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    interpret_view(view.child, apply_layout(view, x, y, width, height)..., projection_matrix, cursor_position, window_size)
end

function detect_click(view::OutsetView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    detect_click(view.child, mouse_state, apply_layout(view, x, y, width, height)..., Int32(parent_z + 1))
end

preferred_width(view::OutsetView)::Bool = preferred_width(view.child)
preferred_height(view::OutsetView)::Bool = preferred_height(view.child)
