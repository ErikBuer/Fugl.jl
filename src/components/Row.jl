struct RowView <: AbstractView
    children::Vector{AnyView}
    spacing::Float32 # Space between children
    on_click::VoidCallback
end

function Row(children::Vector{<:AbstractView}; spacing=10.0, on_click::F=() -> nothing) where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return RowView(any_views(children), spacing, wrap_callback(VoidCallback, on_click))
end

@inline function Row(children::AbstractView...; spacing=10.0, on_click::F=() -> nothing) where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return RowView(any_views(children), spacing, wrap_callback(VoidCallback, on_click))
end

"""
The width `child` of `view` is given out of the row's `width`: its share by `layout_weight`
(`total_weight` is the children's summed) of the space left after spacing. Shared by the layout and
the height measure, so a child that wraps is measured at the width it is drawn at.
"""
function row_child_width(view::RowView, width::Float32, total_weight::Float32, child::AnyView)::Float32
    available_width = width - (length(view.children) - 1) * view.spacing
    return weighted_share(available_width, layout_weight(child), total_weight)
end

function apply_layout(view::RowView, x::Float32, y::Float32, width::Float32, height::Float32)
    # `Row` divides its width between children itself — it never consults their intrinsic widths
    # (`IntrinsicRow` is the container that does) — so the division is by `layout_weight`, an
    # equal split unless a caller weighted a child with `FlexibleWidth(child; weight=…)`.
    child_layouts = Vector{NTuple{4,Float32}}(undef, length(view.children))
    total_weight = sum(layout_weight, view.children; init=0f0)
    child_x = x
    for (i, child) in enumerate(view.children)
        child_width = row_child_width(view, width, total_weight, child)
        child_layouts[i] = (child_x, y, child_width, height)
        child_x += child_width + view.spacing
    end
    return child_layouts
end

function interpret_view(view::RowView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Get the layout for the immediate children
    child_layouts = apply_layout(view, x, y, width, height)

    # Render each child using the calculated layout
    for (child, (child_x, child_y, child_width, child_height)) in zip(view.children, child_layouts)
        interpret_view(child, child_x, child_y, child_width, child_height, projection_matrix, cursor_position, window_size)
    end
end

"""
Detect clicks on the Row and its children.
The method returns the click result with the highest z-height.
"""
function detect_click(view::RowView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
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

    if !inside_component(view, x, y, width, height, mouse_state.x, mouse_state.y)
        return nothing
    end

    if mouse_state.was_clicked[LeftButton]
        return ClickResult(Int32(parent_z + 1), () -> view.on_click())  # Call the on_click function of the row
    end

    return nothing
end

function measure(view::RowView)::Tuple{Float32,Float32}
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
function measure_width(view::RowView, available_height::Float32)::Float32
    if isempty(view.children)
        return 0f0
    end

    return sum(child -> measure_width(child, available_height), view.children; init=0f0) +
           (length(view.children) - 1) * view.spacing
end

"""
Measure the height of the component when constrained by available height.
"""
function measure_height(view::RowView, available_width::Float32)::Float32
    if isempty(view.children)
        return 0f0
    end

    total_weight = sum(layout_weight, view.children; init=0f0)
    return maximum(child -> measure_height(child, row_child_width(view, available_width, total_weight, child)), view.children)
end