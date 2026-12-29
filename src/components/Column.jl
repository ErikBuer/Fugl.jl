struct ColumnView <: AbstractView
    children::Vector{AnyView}
    spacing::Float32 # Space between children
    on_click::VoidCallback
end

function Column(children::Vector{<:AbstractView}; spacing=10.0, on_click::F=() -> nothing) where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return ColumnView(any_views(children), spacing, wrap_callback(VoidCallback, on_click))
end

@inline function Column(children::AbstractView...; spacing=10.0, on_click::F=() -> nothing) where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return ColumnView(any_views(children), spacing, wrap_callback(VoidCallback, on_click))
end

"""
The height `child` of `view` is given out of the column's `height`: its share by `layout_weight`
(`total_weight` is the children's summed) of the space left after spacing. Shared by the layout and
the width measure, so a child whose width follows its height is measured at the height it is drawn at.
"""
function column_child_height(view::ColumnView, height::Float32, total_weight::Float32, child::AnyView)::Float32
    available_height = height - (length(view.children) - 1) * view.spacing
    return weighted_share(available_height, layout_weight(child), total_weight)
end

function apply_layout(view::ColumnView, x::Float32, y::Float32, width::Float32, height::Float32)
    # The height available for each child — divided by `layout_weight`, an equal split unless a
    # caller weighted a child with `FlexibleHeight(child; weight=…)`. See `Row`.
    child_layouts = Vector{NTuple{4,Float32}}(undef, length(view.children))
    total_weight = sum(layout_weight, view.children; init=0f0)
    child_y = y
    for (i, child) in enumerate(view.children)
        child_height = column_child_height(view, height, total_weight, child)
        child_layouts[i] = (x, child_y, width, child_height)
        child_y += child_height + view.spacing
    end
    return child_layouts
end

function interpret_view(view::ColumnView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Get the layout for the immediate children
    child_layouts = apply_layout(view, x, y, width, height)

    # Render each child using the calculated layout
    for (child, (child_x, child_y, child_width, child_height)) in zip(view.children, child_layouts)
        interpret_view(child, child_x, child_y, child_width, child_height, projection_matrix, cursor_position, window_size)
    end
end

"""
Detect clicks on the Column and its children.
The method returns the click result with the highest z-height.
"""
function detect_click(view::ColumnView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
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

    if mouse_state.mouse_down[LeftButton]
        return ClickResult(Int32(parent_z + 1), () -> view.on_click())  # Call the on_click function of the column
    end

    return nothing
end

function measure(view::ColumnView)::Tuple{Float32,Float32}
    if isempty(view.children)
        return (0f0, 0f0)
    end
    max_width = -Inf32
    total_height = 0f0
    for child in view.children
        (child_width, child_height) = measure(child)
        max_width = max(max_width, child_width)
        total_height += child_height
    end
    return (max_width, total_height + (length(view.children) - 1) * view.spacing)
end

"""
Measure the width of the column when constrained by available height.
"""
function measure_width(view::ColumnView, available_height::Float32)::Float32
    if isempty(view.children)
        return 0f0
    end

    total_weight = sum(layout_weight, view.children; init=0f0)
    return maximum(child -> measure_width(child, column_child_height(view, available_height, total_weight, child)), view.children)
end

"""
Measure the height of the column when constrained by available width.
"""
function measure_height(view::ColumnView, available_width::Float32)::Float32
    if isempty(view.children)
        return 0f0
    end

    return sum(child -> measure_height(child, available_width), view.children; init=0f0) +
           (length(view.children) - 1) * view.spacing
end