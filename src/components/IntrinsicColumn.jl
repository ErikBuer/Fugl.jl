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

"""
    intrinsic_layout(children, start, extent, spacing, reduce_spacing_on_overflow, measure_along, place)

How an `IntrinsicColumn` or `IntrinsicRow` divides `extent`, from `start`, along its axis: a child
for which `measure_along(child)` is a number keeps that much, the others (`nothing`) share what is
left by `layout_weight` — an equal split unless a caller asked otherwise — and if the intrinsic
children do not fit with the spacing, the spacing shrinks first (`reduce_spacing_on_overflow`).
`place(position, child_extent)` makes each child's rectangle; the vector of them is the one thing
allocated.
"""
function intrinsic_layout(children::Vector{AnyView}, start::Float32, extent::Float32, spacing::Float32,
    reduce_spacing_on_overflow::Bool, measure_along::M, place::P)::Vector{NTuple{4,Float32}} where {M,P}
    n = length(children)
    layouts = Vector{NTuple{4,Float32}}(undef, n)

    # First pass: each intrinsic child's extent, NaN for a flexible one, kept where its rectangle goes.
    total_intrinsic = 0f0
    total_weight = 0f0
    for (i, child) in enumerate(children)
        intrinsic = measure_along(child)
        if intrinsic === nothing
            total_weight += layout_weight(child)
            layouts[i] = (NaN32, 0f0, 0f0, 0f0)
        else
            total_intrinsic += intrinsic
            layouts[i] = (Float32(intrinsic), 0f0, 0f0, 0f0)
        end
    end

    effective_spacing = spacing
    if reduce_spacing_on_overflow && n > 1 && total_intrinsic + (n - 1) * spacing > extent
        effective_spacing = min(spacing, max(0f0, (extent - total_intrinsic) / (n - 1)))
    end
    remaining = max(0f0, extent - (n - 1) * effective_spacing - total_intrinsic)

    # Second pass: the rectangles.
    position = start
    for (i, child) in enumerate(children)
        intrinsic = layouts[i][1]
        child_extent = isnan(intrinsic) ? weighted_share(remaining, layout_weight(child), total_weight) : intrinsic
        layouts[i] = place(position, child_extent)
        position += child_extent + effective_spacing
    end
    return layouts
end

function apply_layout(view::IntrinsicColumnView, x::Float32, y::Float32, width::Float32, height::Float32)
    return intrinsic_layout(view.children, y, height, view.spacing, view.reduce_spacing_on_overflow,
        child -> preferred_height(child) ? measure_height(child, width) : nothing,
        (child_y, child_height) -> (x, child_y, width, child_height))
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
Measure the width of the component when constrained by available height.
"""
function measure_width(view::IntrinsicColumnView, available_height::Float32)::Float32
    if isempty(view.children)
        return 0.0f0
    end

    # Measure each child's width given the available height
    # For a column, width is the maximum width of any child
    return maximum(child -> measure_width(child, available_height), view.children)
end

"""
Measure the height of the component when constrained by available width.
"""
function measure_height(view::IntrinsicColumnView, available_width::Float32)::Float32
    if isempty(view.children)
        return 0.0f0
    end

    # Measure each child's height given the available width
    # Total height is sum of child heights plus spacing
    return sum(child -> measure_height(child, available_width), view.children; init=0f0) +
           (length(view.children) - 1) * view.spacing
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