using GeometryBasics: Point2f, Mat4

"""
    Pills(pills::Vector{<:Fugl.AbstractView}; horizontal_spacing=6, vertical_spacing=6)
    Pills(labels::Vector{String}; pill_builder=(label)->Pill(label), horizontal_spacing=6, vertical_spacing=6)

Places pills left-to-right and wraps to a new row when the current row exceeds the
available width.
"""
struct PillsView <: Fugl.AbstractView
    pills::Vector{Fugl.AbstractView}
    horizontal_spacing::Float32
    vertical_spacing::Float32
end

function Pills(
    pills::Vector{<:Fugl.AbstractView};
    horizontal_spacing::Real=6.0f0,
    vertical_spacing::Real=6.0f0,
)
    return PillsView(
        Fugl.AbstractView[p for p in pills],
        Float32(horizontal_spacing),
        Float32(vertical_spacing),
    )
end

function Pills(
    labels::Vector{String};
    pill_builder::Function=(label::String) -> Pill(label),
    horizontal_spacing::Real=6.0f0,
    vertical_spacing::Real=6.0f0,
)
    views = Fugl.AbstractView[pill_builder(label) for label in labels]
    return Pills(
        views;
        horizontal_spacing=horizontal_spacing,
        vertical_spacing=vertical_spacing,
    )
end

function single_row_size(view::PillsView)::Tuple{Float32,Float32}
    isempty(view.pills) && return (0.0f0, 0.0f0)

    total_width = 0.0f0
    max_height = 0.0f0

    for (i, pill) in enumerate(view.pills)
        w, h = Fugl.measure(pill)
        total_width += w
        if i < length(view.pills)
            total_width += view.horizontal_spacing
        end
        max_height = max(max_height, h)
    end

    return (total_width, max_height)
end

function wrapped_layout(view::PillsView, available_width::Float32)
    positions = Vector{NTuple{4,Float32}}()

    isempty(view.pills) && return positions, 0.0f0, 0.0f0

    use_wrap = isfinite(available_width) && available_width > 0.0f0

    cursor_x = 0.0f0
    cursor_y = 0.0f0
    row_height = 0.0f0
    max_row_width = 0.0f0

    for pill in view.pills
        pill_width, pill_height = Fugl.measure(pill)

        if use_wrap && cursor_x > 0.0f0 && (cursor_x + pill_width > available_width)
            max_row_width = max(max_row_width, cursor_x - view.horizontal_spacing)
            cursor_x = 0.0f0
            cursor_y += row_height + view.vertical_spacing
            row_height = 0.0f0
        end

        push!(positions, (cursor_x, cursor_y, pill_width, pill_height))

        cursor_x += pill_width + view.horizontal_spacing
        row_height = max(row_height, pill_height)
    end

    if cursor_x > 0.0f0
        max_row_width = max(max_row_width, cursor_x - view.horizontal_spacing)
    end

    total_height = cursor_y + row_height
    return positions, max_row_width, total_height
end

function Fugl.measure(view::PillsView)::Tuple{Float32,Float32}
    return single_row_size(view)
end

function Fugl.measure_width(view::PillsView, available_height::Float32)::Float32
    width, _ = single_row_size(view)
    return width
end

function Fugl.measure_height(view::PillsView, available_width::Float32)::Float32
    _, _, height = wrapped_layout(view, available_width)
    return height
end

function Fugl.preferred_width(::PillsView)::Bool
    return true
end

function Fugl.preferred_height(::PillsView)::Bool
    return true
end

function Fugl.interpret_view(view::PillsView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Fugl.Size)
    positions, _, _ = wrapped_layout(view, width)

    for (pill, (pill_x, pill_y, pill_width, pill_height)) in zip(view.pills, positions)
        Fugl.interpret_view(
            pill,
            x + pill_x,
            y + pill_y,
            pill_width,
            pill_height,
            projection_matrix,
            cursor_position,
            window_size,
        )
    end
end

function Fugl.detect_click(view::PillsView, mouse_state::Fugl.InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{Fugl.ClickResult,Nothing}
    positions, _, _ = wrapped_layout(view, width)

    best_result = nothing
    best_z = typemin(Int32)

    for (pill, (pill_x, pill_y, pill_width, pill_height)) in zip(view.pills, positions)
        click_result = Fugl.detect_click(
            pill,
            mouse_state,
            x + pill_x,
            y + pill_y,
            pill_width,
            pill_height,
            parent_z,
        )

        if click_result !== nothing && click_result.z > best_z
            best_result = click_result
            best_z = click_result.z
        end
    end

    return best_result
end
