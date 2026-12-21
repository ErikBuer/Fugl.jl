struct IntrinsicSizeView <: SizedView
    child::AnyView
end

"""
    IntrinsicSize(child::AbstractView=EmptyView())

The `IntrinsicSize` component is used to wrap a child view and ensure that it uses its intrinsic size for layout.
This is useful for components that should not stretch to fill their parent container, but rather use their natural size.
"""
function IntrinsicSize(child::AbstractView=EmptyView())
    return IntrinsicSizeView(child)
end

"""
The rectangle the child is drawn in: its intrinsic size, no larger than the room given, at the
top left. (As `AlignHorizontal`'s is; it used to be the child's own `apply_layout` of that
rectangle, whose type depends on the child.)
"""
function apply_layout(view::IntrinsicSizeView, x::Float32, y::Float32, width::Float32, height::Float32)
    intrinsic_width, intrinsic_height = measure(view.child)
    return (x, y, min(intrinsic_width, width), min(intrinsic_height, height))
end

function interpret_view(view::IntrinsicSizeView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Render the child view using its intrinsic size
    intrinsic_width, intrinsic_height = measure(view.child)
    final_width = min(intrinsic_width, width)
    final_height = min(intrinsic_height, height)

    interpret_view(view.child, x, y, final_width, final_height, projection_matrix, cursor_position, window_size)
end

function detect_click(view::IntrinsicSizeView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    # Use the same size calculation as interpret_view
    intrinsic_width, intrinsic_height = measure(view.child)
    final_width = min(intrinsic_width, width)
    final_height = min(intrinsic_height, height)

    # Forward the click detection to the child with correct dimensions
    return detect_click(view.child, mouse_state, x, y, final_width, final_height, parent_z)
end

function measure(view::IntrinsicSizeView)::Tuple{Float32,Float32}
    return measure(view.child)
end

function measure_height(view::IntrinsicSizeView, available_width::Float32)::Float32
    # Measure the intrinsic height of the child
    return measure_height(view.child, available_width)
end

function measure_width(view::IntrinsicSizeView, available_height::Float32)::Float32
    # Measure the intrinsic width of the child
    return measure_width(view.child, available_height)
end

function preferred_size(view::IntrinsicSizeView)::Bool
    return true
end