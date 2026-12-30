"""
Legend component for displaying plot element labels with visual representations.
"""
struct LegendView <: AbstractView
    elements::Vector{AbstractPlotElement}
    text_style::TextStyle
    text_style_hover::TextStyle
    spacing::Float32
    item_height::Float32
    sample_width::Float32  # Width of the visual sample (line/marker)
    on_click::Union{IntCallback,Nothing}  # Callback(index::Int) when legend item clicked
    on_element_hover::Union{Callback{Nothing,Tuple{Union{Int,Nothing}}},Nothing}  # Callback(idx::Union{Int,Nothing}) when hover changes
end

function Legend(
    elements::Vector{<:AbstractPlotElement};
    text_style::TextStyle=TextStyle(size_points=12, color=Vec4f(0.9, 0.9, 0.95, 1.0)),
    text_style_hover::TextStyle=TextStyle(size_points=12, color=Vec4f(1.0, 1.0, 1.0, 1.0)),
    spacing::Float32=8.0f0,
    item_height::Float32=20.0f0,
    sample_width::Float32=30.0f0,
    on_click::F1=nothing,
    on_element_hover::F2=nothing
) where {F1,F2}  # `F1`, `F2`: an argument only passed on is compiled for `Function` otherwise
    return LegendView(elements, text_style, text_style_hover, spacing, item_height, sample_width,
        on_click === nothing ? nothing : wrap_callback(IntCallback, on_click),
        on_element_hover === nothing ? nothing : wrap_callback(Callback{Nothing,Tuple{Union{Int,Nothing}}}, on_element_hover))
end

function measure(view::LegendView)::Tuple{Float32,Float32}
    # Filter elements that have labels
    labeled_elements = filter(e -> !isempty(plot_element_label(e)), view.elements)

    if isempty(labeled_elements)
        return (0.0f0, 0.0f0)
    end

    # Calculate maximum text width
    max_text_width = 0.0f0
    for element in labeled_elements
        text_view = TextLabel(plot_element_label(element), style=view.text_style)
        text_measure = measure(text_view)
        max_text_width = max(max_text_width, text_measure[1])
    end

    # Total width = sample width + spacing + text width
    total_width = view.sample_width + view.spacing + max_text_width

    # Total height = (number of items * item_height) + (spacing between items)
    num_items = length(labeled_elements)
    total_height = num_items * view.item_height + (num_items - 1) * view.spacing

    return (total_width, total_height)
end

function apply_layout(view::LegendView, x::Float32, y::Float32, width::Float32, height::Float32)
    return (x, y, width, height)
end

function interpret_view(view::LegendView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Filter elements that have labels
    labeled_elements = filter(e -> !isempty(plot_element_label(e)), view.elements)

    if isempty(labeled_elements)
        return
    end

    # Available width for the text area (constrained to legend width)
    available_text_width = max(1.0f0, width - view.sample_width - view.spacing)

    current_y = y + height  # Start from top

    for element in labeled_elements
        # Calculate item position (move down for each item)
        item_y = current_y - view.item_height

        # Render the visual sample for this element
        sample_center_x = x + view.sample_width / 2.0f0
        sample_center_y = item_y + view.item_height / 2.0f0

        as_plot_element(element) do element
            render_legend_sample(element, sample_center_x, sample_center_y, view.sample_width, view.item_height, projection_matrix)
        end

        # Render the label text (with reduced opacity if muted, or hover style)
        is_locally_hovered = cursor_position[1] >= x && cursor_position[1] <= x + width &&
                             cursor_position[2] >= item_y && cursor_position[2] <= item_y + view.item_height
        is_visually_hovered = plot_element_hovered(element) || is_locally_hovered
        text_x = x + view.sample_width + view.spacing
        base_style = is_visually_hovered ? view.text_style_hover : view.text_style
        text_style = if plot_element_muted(element)
            # Reduce opacity for muted elements
            muted_color = Vec4f(base_style.color[1], base_style.color[2], base_style.color[3], 0.4f0)
            TextStyle(size_points=base_style.size_points, color=muted_color)
        else
            base_style
        end
        text_view = TextLabel(plot_element_label(element), style=text_style, horizontal_align=:left, wrap_text=false)
        text_measure = measure(text_view)

        # Center text vertically within item height
        text_y = item_y + (view.item_height - text_measure[2]) / 2.0f0

        # Clip text to the available width so long labels don't overflow
        interpret_view(text_view, text_x, text_y, available_text_width, text_measure[2], projection_matrix, cursor_position, window_size)

        # Move to next item
        current_y -= (view.item_height + view.spacing)
    end
end

function detect_click(view::LegendView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    mouse_x = input_state.x
    mouse_y = input_state.y

    labeled_elements = filter(e -> !isempty(plot_element_label(e)), view.elements)

    # Hover detection — fires callback only when mouse is within legend bounds
    if view.on_element_hover !== nothing && !isempty(labeled_elements) &&
       mouse_x >= x && mouse_x <= x + width && mouse_y >= y && mouse_y <= y + height
        current_y = y + height
        new_hover_idx::Union{Int,Nothing} = nothing

        for element in labeled_elements
            item_y = current_y - view.item_height
            if mouse_x >= x && mouse_x <= x + width &&
               mouse_y >= item_y && mouse_y <= item_y + view.item_height
                new_hover_idx = findfirst(e -> e === element, view.elements)
                break
            end
            current_y -= (view.item_height + view.spacing)
        end

        current_hover_idx = findfirst(plot_element_hovered, view.elements)
        if new_hover_idx !== current_hover_idx
            view.on_element_hover(new_hover_idx)
        end
    end

    # If no click callback, don't handle clicks
    if view.on_click === nothing
        return nothing
    end

    # Check if left mouse button was clicked
    if !input_state.was_clicked[LeftButton]
        return nothing
    end

    # Check if click is within legend bounds
    if mouse_x < x || mouse_x > x + width || mouse_y < y || mouse_y > y + height
        return nothing
    end

    # Filter elements that have labels
    if isempty(labeled_elements)
        return nothing
    end

    current_y = y + height  # Start from top

    for (i, element) in enumerate(labeled_elements)
        # Calculate item position
        item_y = current_y - view.item_height

        # Check if click is within this item's bounds
        if mouse_y >= item_y && mouse_y <= item_y + view.item_height
            # Find the actual index in the original elements array
            actual_index = findfirst(e -> e === element, view.elements)
            if actual_index !== nothing
                # Return ClickResult to consume the click and call the callback
                return ClickResult(Int32(parent_z + 1), () -> view.on_click(actual_index))
            end
        end

        # Move to next item
        current_y -= (view.item_height + view.spacing)
    end

    return nothing
end

# Render visual samples for different element types
function render_legend_sample(element::LinePlotElement, center_x::Float32, center_y::Float32, sample_width::Float32, sample_height::Float32, projection_matrix::Mat4{Float32})
    # Draw a short line segment in the element's style
    line_start_x = center_x - sample_width / 3.0f0
    line_end_x = center_x + sample_width / 3.0f0

    # Apply reduced opacity if muted
    color = element.muted ? Vec4f(element.color[1], element.color[2], element.color[3], element.color[4] * 0.4f0) : element.color
    draw_width = element.hovered ? element.hover_width : element.width

    # Create a simple line batch
    batch = LineBatch()
    line_points = [Point2f(line_start_x, center_y), Point2f(line_end_x, center_y)]
    add_line!(batch, line_points, color, draw_width, element.line_style)
    draw_lines(current_backend(), batch, projection_matrix)
end

function render_legend_sample(element::ScatterPlotElement, center_x::Float32, center_y::Float32, sample_width::Float32, sample_height::Float32, projection_matrix::Mat4{Float32})
    # Apply reduced opacity if muted
    fill_color = element.muted ? Vec4f(element.fill_color[1], element.fill_color[2], element.fill_color[3], element.fill_color[4] * 0.4f0) : element.fill_color
    border_color = element.muted ? Vec4f(element.border_color[1], element.border_color[2], element.border_color[3], element.border_color[4] * 0.4f0) : element.border_color
    draw_size = element.hovered ? element.hover_marker_size : element.marker_size
    draw_bw = element.hovered ? element.hover_border_width : element.border_width

    # Draw a single marker in the element's style
    batch = MarkerBatch()
    add_marker!(batch, Point2f(center_x, center_y), draw_size, fill_color, border_color, draw_bw, element.marker_type)
    draw_markers(current_backend(), batch, projection_matrix)
end

function render_legend_sample(element::StemPlotElement, center_x::Float32, center_y::Float32, sample_width::Float32, sample_height::Float32, projection_matrix::Mat4{Float32})
    # Apply reduced opacity if muted
    fill_color = element.muted ? Vec4f(element.fill_color[1], element.fill_color[2], element.fill_color[3], element.fill_color[4] * 0.4f0) : element.fill_color
    border_color = element.muted ? Vec4f(element.border_color[1], element.border_color[2], element.border_color[3], element.border_color[4] * 0.4f0) : element.border_color

    # Draw just the marker (as specified in requirements)
    batch = MarkerBatch()
    add_marker!(batch, Point2f(center_x, center_y), element.marker_size, fill_color, border_color, element.border_width, element.marker_type)
    draw_markers(current_backend(), batch, projection_matrix)
end

function render_legend_sample(element::MeshPlotElement, center_x::Float32, center_y::Float32, sample_width::Float32, sample_height::Float32, projection_matrix::Mat4{Float32})
    # A swatch of the fill: its colour, or the colormap from low to high in a few steps
    width = sample_width * 2.0f0 / 3.0f0
    half_height = sample_height / 4.0f0
    left = center_x - width / 2.0f0
    steps = isempty(element.values) ? 1 : 8
    mesh = TriangleMesh()
    for step in 1:steps
        x0 = left + width * (step - 1) / steps
        x1 = left + width * step / steps
        red, green, blue = colormap_color(element.colormap, (step - 0.5f0) / steps)
        color = steps == 1 ? element.color : Vec4f(red, green, blue, 1.0f0)
        element.muted && (color = Vec4f(color[1], color[2], color[3], color[4] * 0.4f0))
        add_quad!(mesh, Point2f(x0, center_y - half_height), Point2f(x1, center_y - half_height),
            Point2f(x1, center_y + half_height), Point2f(x0, center_y + half_height), color)
    end
    draw_triangle_mesh(current_backend(), mesh, projection_matrix)
end

function render_legend_sample(element::VectorPlotElement, center_x::Float32, center_y::Float32, sample_width::Float32, sample_height::Float32, projection_matrix::Mat4{Float32})
    # One arrow in the element's style, from the middle of the scale when it is coloured by magnitude
    low, high = element.value_range
    color = vector_color(element, (low + high) / 2.0f0)
    element.muted && (color = Vec4f(color[1], color[2], color[3], color[4] * 0.4f0))
    shafts, heads = LineBatch(), TriangleMesh()
    reach = Point2f(sample_width / 3.0f0, 0.0f0)
    center = Point2f(center_x, center_y)
    add_arrow!(shafts, heads, center - reach, center + reach, color, element.width, element.head_size,
        element.line_style, arrow_softness())
    draw_lines(current_backend(), shafts, projection_matrix)
    draw_triangle_mesh(current_backend(), heads, projection_matrix)
end

# Fallback for other element types
function render_legend_sample(element::AbstractPlotElement, center_x::Float32, center_y::Float32, sample_width::Float32, sample_height::Float32, projection_matrix::Mat4{Float32})
    # Default: draw nothing
end
