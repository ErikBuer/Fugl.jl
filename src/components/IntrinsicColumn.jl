struct IntrinsicColumnView <: AbstractView
    children::Vector{AnyView}
    spacing::Float32 # Space between children
    reduce_spacing_on_overflow::Bool # If true, reduce spacing before clipping when space is tight
    on_click::VoidCallback
end

function IntrinsicColumn(children::Vector{<:AbstractView}; spacing=10.0, reduce_spacing_on_overflow=true, on_click::F=() -> nothing) where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return IntrinsicColumnView(any_views(children), spacing, reduce_spacing_on_overflow, wrap_callback(VoidCallback, on_click))
end

@inline function IntrinsicColumn(children::AbstractView...; spacing=10.0, reduce_spacing_on_overflow=true, on_click::F=() -> nothing) where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return IntrinsicColumnView(any_views(children), spacing, reduce_spacing_on_overflow, wrap_callback(VoidCallback, on_click))
end

function apply_layout(view::IntrinsicColumnView, x::Float32, y::Float32, width::Float32, height::Float32)
    n = length(view.children)

    # First pass: gather intrinsic heights
    intrinsic_heights = Float32[]
    is_intrinsic = Bool[]
    for child in view.children
        if preferred_height(child)
            push!(intrinsic_heights, measure_height(child, width))
            push!(is_intrinsic, true)
        else
            push!(intrinsic_heights, 0f0)
            push!(is_intrinsic, false)
        end
    end
    total_intrinsic_height = sum(intrinsic_heights)
    # Flexible children share the leftover in proportion to their weights (see `layout_weight`),
    # which is an equal split unless a caller asked otherwise.
    weights = Float32[is_intrinsic[i] ? 0f0 : layout_weight(child) for (i, child) in enumerate(view.children)]
    total_weight = sum(weights)

    # Calculate spacing - reduce if needed when reduce_spacing_on_overflow is true
    effective_spacing = view.spacing
    if view.reduce_spacing_on_overflow && n > 1
        available_height = height
        total_spacing_needed = (n - 1) * view.spacing
        total_content_height = total_intrinsic_height + total_spacing_needed

        # If content doesn't fit with full spacing, reduce spacing
        if total_content_height > available_height
            max_possible_spacing = max(0f0, (available_height - total_intrinsic_height) / (n - 1))
            effective_spacing = min(view.spacing, max_possible_spacing)
        end
    end

    total_spacing = (n - 1) * effective_spacing
    remaining_height = max(0f0, height - total_spacing - total_intrinsic_height)

    # Second pass: assign layouts
    child_y = y
    child_layouts = NTuple{4,Float32}[]
    for (i, child) in enumerate(view.children)
        child_height = is_intrinsic[i] ? intrinsic_heights[i] :
                       (total_weight > 0f0 ? remaining_height * weights[i] / total_weight : 0f0)
        push!(child_layouts, (x, child_y, width, child_height))
        child_y += child_height + effective_spacing
    end

    return child_layouts
end

function interpret_view(view::IntrinsicColumnView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    child_layouts = apply_layout(view, x, y, width, height)
    for (child, (child_x, child_y, child_width, child_height)) in zip(view.children, child_layouts)
        interpret_view(child, child_x, child_y, child_width, child_height, projection_matrix, cursor_position, window_size)
    end
end

"""
Detect clicks on the IntrinsicColumn and its children.
The method returns the click result with the highest z-height.
"""
function detect_click(view::IntrinsicColumnView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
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
        return ClickResult(Int32(parent_z + 1), () -> view.on_click())  # Call the on_click function of the column
    end

    return nothing
end

function measure(view::IntrinsicColumnView)::Tuple{Float32,Float32}
    if isempty(view.children)
        return (0f0, 0f0)
    end
    child_sizes = [measure(child) for child in view.children]
    max_width = maximum(s[1] for s in child_sizes)
    total_height = sum(s[2] for s in child_sizes) + (length(view.children) - 1) * view.spacing

    return (max_width, total_height)
end

"""
Measure the width of the component when constrained by available height.
"""
function measure_width(view::IntrinsicColumnView, available_height::Float32)::Float32
    if isempty(view.children)
        return 0.0f0
    end

    # Measure each child's width given the available height
    child_widths = [measure_width(child, available_height) for child in view.children]

    # For a column, width is the maximum width of any child
    max_width = maximum(child_widths)

    return max_width
end

"""
Measure the height of the component when constrained by available width.
"""
function measure_height(view::IntrinsicColumnView, available_width::Float32)::Float32
    if isempty(view.children)
        return 0.0f0
    end

    # Measure each child's height given the available width
    child_heights = [measure_height(child, available_width) for child in view.children]

    # Total height is sum of child heights plus spacing
    total_height = sum(child_heights) + (length(view.children) - 1) * view.spacing

    return total_height
end

"""
Preferred width - IntrinsicColumn has preferred width if any child does.
"""
function preferred_width(view::IntrinsicColumnView)::Bool
    return any(preferred_width(child) for child in view.children)
end

"""
Preferred height - IntrinsicColumn has preferred height only if ALL children do.
If any child is flexible (fills remaining space), the column's total height is
unknown at measure time and must be allocated by the parent layout.
"""
function preferred_height(view::IntrinsicColumnView)::Bool
    return all(preferred_height(child) for child in view.children)
end