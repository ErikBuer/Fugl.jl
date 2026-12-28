# The child's type is a parameter rather than an `AnyView` (as other wrappers keep theirs): Focus
# calls what is not in a `ViewTable` on it — `detect_click` with the `is_focused` keyword, which
# only views that take focus accept, and `apply_layout` — and a concrete child keeps those calls
# static, so they need no table and compile under `juliac --trim`.
struct FocusView{V<:AbstractView} <: AbstractView
    child::V
    is_focused::Bool
    on_focus_change::BoolCallback  # Callback when focus changes: (is_focused::Bool) -> nothing
    on_focus::VoidCallback         # Callback when focus is gained: () -> nothing
    on_blur::VoidCallback          # Callback when focus is lost: () -> nothing
end

"""
Focus wraps a component to provide focus management.
Focus is gained on left mouse button down inside the component.
Focus is lost on left mouse button down outside the component.

Usage:
```julia
focus_state = Ref(false)

Focus(
    my_component;
    is_focused=focus_state[],
    on_focus_change=(focused) -> focus_state[] = focused
)
```
"""
function Focus(child::AbstractView;
    is_focused::Bool=false,
    on_focus_change::F1=(focused::Bool) -> nothing,
    on_focus::F2=() -> nothing,
    on_blur::F3=() -> nothing
) where {F1,F2,F3}  # `F1`, `F2`, `F3`: an argument only passed on is compiled for `Function` otherwise
    return FocusView(child, is_focused,
        wrap_callback(BoolCallback, on_focus_change),
        wrap_callback(VoidCallback, on_focus),
        wrap_callback(VoidCallback, on_blur))
end

# Measurement functions - just pass through to child
function measure(view::FocusView)::Tuple{Float32,Float32}
    return measure(view.child)
end

function measure_width(view::FocusView, available_height::Float32)::Float32
    return measure_width(view.child, available_height)
end

function measure_height(view::FocusView, available_width::Float32)::Float32
    return measure_height(view.child, available_width)
end

function apply_layout(view::FocusView, x::Float32, y::Float32, width::Float32, height::Float32)
    return apply_layout(view.child, x, y, width, height)
end

# Rendering - just pass through to child
function interpret_view(view::FocusView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Just render the child - Focus is invisible
    interpret_view(view.child, x, y, width, height, projection_matrix, cursor_position, window_size)
end

function blur(view::FocusView)
    if view.is_focused
        view.on_focus_change(false)
        view.on_blur()  # Call blur callback. Runs no matter what z-height.
    end
end

# Focus detection and management
function detect_click(view::FocusView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    is_mouse_inside = inside_component(view, x, y, width, height, input_state.x, input_state.y)

    is_focused = view.is_focused

    # Handle focus changes on left mouse button down
    if input_state.mouse_down[LeftButton]
        if is_mouse_inside && !view.is_focused
            # Gain focus - mouse down inside and not currently focused
            view.on_focus_change(true)
            view.on_focus()
            is_focused = true
        elseif !is_mouse_inside && view.is_focused
            # Lose focus - mouse down outside and currently focused
            view.on_focus_change(false)
            view.on_blur()
            is_focused = false
        end
    end

    # Forward to child with is_focused kwarg
    return detect_click(view.child, input_state, x, y, width, height, Int32(parent_z + 1); is_focused=is_focused)
end