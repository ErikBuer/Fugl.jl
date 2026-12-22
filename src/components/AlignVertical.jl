struct AlignVerticalView <: AbstractView
    child::AnyView
    alignment::Symbol  # :top, :middle, :bottom
end

"""
    AlignVertical(child::AbstractView, alignment::Symbol)

Aligns a sized child component vertically within its container.

# Arguments
- `child`: A AbstractView component that has intrinsic dimensions
- `alignment`: Vertical alignment (:top, :middle, :bottom)

# Example
```julia
AlignVertical(IntrinsicSize(Image("logo.png")), :top)
AlignVertical(FixedSize(TextLabel("Hello"), 100.0f0, 50.0f0), :middle)
```
"""
function AlignVertical(child::AbstractView, alignment::Symbol=:middle)
    if alignment ∉ (:top, :middle, :bottom)
        error("Invalid vertical alignment: $alignment. Must be :top, :middle, or :bottom")
    end
    require_sized_child(child, "AlignVertical")
    return AlignVerticalView(child, alignment)
end

"""
    require_sized_child(child, aligner)

Throw unless `child` is a `SizedView` (or an `AnyView` holding one): the aligners place
their child at its own size, which only a sized view states. The child is kept as an `AnyView`,
so the field no longer checks this itself.
"""
function require_sized_child(child::AbstractView, aligner::String)
    wrapped = child isa AnyView ? child.view : child
    wrapped isa SizedView && return nothing
    throw(ArgumentError("$aligner needs a child with a size of its own, a `SizedView`; got " *
                        "$(nameof(typeof(wrapped))). Wrap it in `IntrinsicSize`, `FixedSize` or the like."))
end

@inline AlignTop(child::AbstractView) = AlignVertical(child, :top)
@inline AlignMiddle(child::AbstractView) = AlignVertical(child, :middle)
@inline AlignBottom(child::AbstractView) = AlignVertical(child, :bottom)

function measure(view::AlignVerticalView)::Tuple{Float32,Float32}
    # Return the child's preferred size
    return measure(view.child)
end

function measure_width(view::AlignVerticalView, available_height::Float32)::Float32
    # Measure the child's width at the given height
    child_width = measure_width(view.child, available_height)
    return child_width
end

function measure_height(view::AlignVerticalView, available_width::Float32)::Float32
    # Measure the child's height at the given width
    child_height = measure_height(view.child, available_width)
    return child_height
end

function apply_layout(view::AlignVerticalView, x::Float32, y::Float32, width::Float32, height::Float32)
    # Get the child's preferred size
    child_width, child_height = measure(view.child)

    # Use the child's preferred width, but allow it to use available width if smaller
    final_child_width = min(child_width, width)
    final_child_height = min(child_height, height)    # Calculate horizontal centering (always center horizontally)
    child_x = x + (width - final_child_width) / 2

    # Calculate vertical alignment
    if view.alignment == :top
        child_y = y
    elseif view.alignment == :middle
        child_y = y + (height - final_child_height) / 2
    else  # :bottom
        child_y = y + height - final_child_height
    end

    return (child_x, child_y, final_child_width, final_child_height)
end

function interpret_view(view::AlignVerticalView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Get the child's layout
    child_x, child_y, child_width, child_height = apply_layout(view, x, y, width, height)

    # Render the child
    interpret_view(view.child, child_x, child_y, child_width, child_height, projection_matrix, cursor_position, window_size)
end

function detect_click(view::AlignVerticalView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    # Get the child's layout and forward click detection
    child_x, child_y, child_width, child_height = apply_layout(view, x, y, width, height)
    return detect_click(view.child, mouse_state, child_x, child_y, child_width, child_height, parent_z)
end

"""
Check if the component has a preferred width.
"""
function preferred_width(view::AlignVerticalView)::Bool
    return preferred_width(view.child)
end

"""
No: it takes all the height it is given, to place its child in. Answering the child's preference
let an `IntrinsicColumn` (a `Card`'s content) hand it exactly the child's height, leaving nothing to
align in. To size it to its child anyway, wrap it in `IntrinsicHeight`.
"""
preferred_height(::AlignVerticalView)::Bool = false