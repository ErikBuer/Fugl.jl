struct IntrinsicRowView <: AbstractView
    children::Vector{AnyView}
    spacing::Float32 # Space between children
    reduce_spacing_on_overflow::Bool # If true, reduce spacing before clipping when space is tight
    on_click::VoidCallback
end

function IntrinsicRow(children::Vector{<:AbstractView}; spacing=10.0, reduce_spacing_on_overflow=true, on_click::F=() -> nothing) where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return IntrinsicRowView(any_views(children), spacing, reduce_spacing_on_overflow, wrap_callback(VoidCallback, on_click))
end

@inline function IntrinsicRow(children::AbstractView...; spacing=10.0, reduce_spacing_on_overflow=true, on_click::F=() -> nothing) where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return IntrinsicRowView(any_views(children), spacing, reduce_spacing_on_overflow, wrap_callback(VoidCallback, on_click))
end

function apply_layout(view::IntrinsicRowView, x::Float32, y::Float32, width::Float32, height::Float32)
    return intrinsic_layout(view.children, x, width, view.spacing, view.reduce_spacing_on_overflow,
        child -> preferred_width(child) ? measure_width(child, height) : nothing,
        (child_x, child_width) -> (child_x, y, child_width, height))
end

function interpret_view(view::IntrinsicRowView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    child_layouts = apply_layout(view, x, y, width, height)
    for (child, (child_x, child_y, child_width, child_height)) in zip(view.children, child_layouts)
        interpret_view(child, child_x, child_y, child_width, child_height, projection_matrix, cursor_position, window_size)
    end
end

"""
Detect clicks on the IntrinsicRow and its children.
The method returns the click result with the highest z-height.
"""
function detect_click(view::IntrinsicRowView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    # Get the layout for the immediate children
    child_layouts = apply_layout(view, x, y, width, height)

    click_result::Union{ClickResult,Nothing} = nothing

    # Traverse each child and check for clicks
    for (child, (child_x, child_y, child_width, child_height)) in zip(view.children, child_layouts)
        # Recursively check the child
        child_click_result = detect_click(child, mouse_state, child_x, child_y, child_width, child_height, Int32(parent_z + 1))

        if child_click_result === nothing
            continue
        end

        if click_result === nothing
            click_result = child_click_result
            continue
        end

        if click_result.z_height < child_click_result.z_height
            click_result = child_click_result
        end
    end

    if click_result !== nothing
        return click_result
    end

    if !inside_component(view, x, y, width, height, Float32(mouse_state.x), Float32(mouse_state.y))
        return nothing
    end

    if mouse_state.was_clicked[LeftButton]
        return ClickResult(Int32(parent_z + 1), () -> view.on_click())  # Call the on_click function of the row
    end

    return nothing
end

function measure(view::IntrinsicRowView)::Tuple{Float32,Float32}
    if isempty(view.children)
        return (0f0, 0f0)
    end
    total_width = 0f0
    max_height = -Inf32
    for child in view.children
        (child_width, child_height) = measure(child)
        total_width += child_width
        max_height = max(max_height, child_height)
    end
    return (total_width + (length(view.children) - 1) * view.spacing, max_height)
end

"""
Measure the width of the component when constrained by available height.
"""
function measure_width(view::IntrinsicRowView, available_height::Float32)::Float32
    if isempty(view.children)
        return 0.0f0
    end

    # Total width is sum of child widths plus spacing
    return sum(child -> measure_width(child, available_height), view.children; init=0f0) +
           (length(view.children) - 1) * view.spacing
end

"""
Measure the height of the component when constrained by available width.
"""
function measure_height(view::IntrinsicRowView, available_width::Float32)::Float32
    if isempty(view.children)
        return 0.0f0
    end

    # Only take max over children with a fixed preferred height, each measured at the width it is given
    # For a row, height is the maximum height of any preferred child, each measured at the width
    # the layout gives it (an intrinsic one's measured at no height, as before).
    layouts = apply_layout(view, 0f0, 0f0, available_width, 0f0)
    max_height = 0f0
    for (child, (_, _, child_width, _)) in zip(view.children, layouts)
        preferred_height(child) && (max_height = max(max_height, measure_height(child, child_width)))
    end
    return max_height
end

"""
Preferred width - IntrinsicRow has preferred width only if ALL children do.
If any child is flexible (fills remaining space), the row's total width is
unknown at measure time and must be allocated by the parent layout.
"""
function preferred_width(view::IntrinsicRowView)::Bool
    return all(preferred_width(child) for child in view.children)
end

"""
Preferred height if any of the children has.
"""
function preferred_height(view::IntrinsicRowView)::Bool
    return any(preferred_height(child) for child in view.children)
end