abstract type AbstractView end

"""
Abstract type for views that have constrained/intrinsic sizing behavior.
These views know their preferred dimensions and can be used with alignment components.
Examples: IntrinsicSize, FixedSize, IntrinsicWidth, IntrinsicHeight, etc.
"""
abstract type SizedView <: AbstractView end

"""
    interpret_view(component::AbstractView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)

Interpret the view of a GUI component.
This function is responsible for interpreting the view of a GUI component based on its layout and properties.
"""
function interpret_view(component::AbstractView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    error("interpret_view not implemented for component of type $(typeof(component))")
end

"""
    apply_layout(component::AbstractView)

Apply layout to a GUI component and its children.
This function calculates and applies the layout to components.
The `interpret_view` function then uses the positions and sizes calculated by this function.
"""
function apply_layout(component::AbstractView)
    error("apply_layout is not implemented for $(typeof(component))")
end

function handle_key_input(component::AbstractView, input_state::InputState)
    error("handle_key_input is not implemented for $(typeof(component))")
end

"""
    blur(::AbstractView)

Blurs (de-focuses) the component.
"""
function blur(::AbstractView) end

function detect_click(view::AbstractView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    nothing
end

function detect_click(view::AbstractView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32, is_focused::Bool)::Union{ClickResult,Nothing}
    nothing
end

"""
Measure the intrinsic size of a component.
"""
function measure(view::AbstractView)::Tuple{Float32,Float32}
    # Default implementation: components occupy the parent's size
    return (Inf32, Inf32)  # Width and height
end

"""
Measure the intrinsic height of a component given an available width.
"""
function measure_height(view::AbstractView, available_width::Float32)::Float32
    error("measure_height is not implemented for $(typeof(view))")
    return NaN32
end

"""
Measure the intrinsic width of a component given an available height.
"""
function measure_width(view::AbstractView, available_height::Float32)::Float32
    error("measure_width is not implemented for $(typeof(view))")
    return NaN32
end

"""
Check if the component has a preferred width.
"""
function preferred_width(view::AbstractView)::Bool
    return false
end

"""
Check if the component has a preferred height.
"""
function preferred_height(view::AbstractView)::Bool
    return false
end

"""
Check if the component has a preferred size.
"""
@inline function preferred_size(view::AbstractView)::Bool
    return preferred_width(view) || preferred_height(view)
end

"""
    layout_weight(view) -> Float32

How large a share of the leftover space a child claims when a `Row`/`Column`/`IntrinsicRow`/
`IntrinsicColumn` divides it. Weights are relative: two children weighted 3 and 1 split the
leftover 75/25, whatever the parent's actual size is.

This is the size-independent alternative to `FixedWidth`: a fixed pixel width is a different
*fraction* of the parent at every parent size, which is what makes a fixed sidebar (a colorbar, a
legend) swallow a shrinking container. `FlexibleWidth(child; weight=…)`/`FlexibleHeight` are how a
caller sets it; everything else weighs 1.
"""
layout_weight(::AbstractView)::Float32 = 1.0f0

"""
    weighted_share(available, weight, total_weight) -> Float32

A child's part of `available` space: its `weight` out of `total_weight`, the children's
[`layout_weight`](@ref)s summed. Nothing when nothing weighs anything.
"""
weighted_share(available::Float32, weight::Float32, total_weight::Float32)::Float32 =
    total_weight > 0f0 ? available * weight / total_weight : 0f0