include("line_batch.jl")

"""
Split line data at NaN values into separate continuous segments.
Returns a vector of (x_segment, y_segment) tuples.
"""
function split_line_at_nan(x_data::Vector{Float32}, y_data::Vector{Float32})
    segments = Tuple{Vector{Float32},Vector{Float32}}[]

    if length(x_data) != length(y_data) || isempty(x_data)
        return segments
    end

    current_x = Float32[]
    current_y = Float32[]

    for i in 1:length(x_data)
        x_val = x_data[i]
        y_val = y_data[i]

        if isnan(x_val) || isnan(y_val)
            # NaN encountered - finish current segment if it has data
            if length(current_x) >= 2
                push!(segments, (copy(current_x), copy(current_y)))
            end
            # Start new segment
            empty!(current_x)
            empty!(current_y)
        else
            # Add point to current segment
            push!(current_x, x_val)
            push!(current_y, y_val)
        end
    end

    # Add final segment if it has data
    if length(current_x) >= 2
        push!(segments, (copy(current_x), copy(current_y)))
    end

    return segments
end

# Optimized line drawing using enhanced shader with line style support
function draw_line_plot(
    x_data::Vector{Float32},
    y_data::Vector{Float32},
    transform_func::Function,
    color::Vec4{Float32},
    width::Float32,
    line_style::LinePattern,
    projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0
)
    if length(x_data) != length(y_data) || length(x_data) < 2
        return
    end

    # Create batch
    batch = LineBatch()

    # Split data at NaN values and process each segment separately
    segments = split_line_at_nan(x_data, y_data)

    for (seg_x, seg_y) in segments
        if length(seg_x) >= 2  # Need at least 2 points for a line
            # Transform data points to screen coordinates
            screen_points = Vector{Point2f}()
            sizehint!(screen_points, length(seg_x))

            for i in 1:length(seg_x)
                screen_x, screen_y = transform_func(seg_x[i], seg_y[i])
                push!(screen_points, Point2f(screen_x, screen_y))
            end

            # Add this line segment to the batch
            add_line!(batch, screen_points, color, width, line_style)
        end
    end

    # Draw the batch
    draw_lines(current_backend(), batch, projection_matrix; anti_aliasing_width=anti_aliasing_width)
end

"""
    push_capped_line_quads!(vertices, shapes, batch, anti_aliasing_width) -> Int

Append a `LineBatch`'s segments to a flat batch's vectors (`flat_batch.jl`): one quad per segment,
extended by half a width at both ends so a cap has room, its texture coordinate the distance from
the segment's start and from its centre line. Each segment's two shape texels: width, pattern, cap,
anti-aliasing width; length, and the dash progress at its start and end. A segment of no length is
skipped, as the line shader collapsed it. Returns the number of quads. Pure CPU work, so the null
backend runs it too.
"""
function push_capped_line_quads!(vertices::Vector{Float32}, shapes::Vector{Float32}, batch::LineBatch,
    anti_aliasing_width::Float32)::Int
    quads = 0
    for line in eachindex(batch.segment_starts)
        first_point = Int(batch.segment_starts[line])
        point_count = Int(batch.segment_lengths[line])
        point_count < 2 && continue
        color = batch.colors[first_point]
        width = batch.widths[first_point]
        pattern = batch.line_patterns[first_point]
        cap = batch.line_caps[first_point]
        half_width = width * 0.5f0
        for i in first_point:(first_point+point_count-2)
            start_point = batch.points[i]
            direction = batch.points[i+1] - start_point
            segment_length = norm(direction)
            segment_length == 0.0f0 && continue
            unit = direction / segment_length
            perp = Point2f(-unit[2], unit[1]) * half_width
            extension = unit * half_width
            end_point = start_point + direction
            shape = length(shapes) ÷ 4
            push!(shapes, width, pattern, cap, anti_aliasing_width,
                segment_length, batch.line_progresses[i], batch.line_progresses[i+1], 0.0f0)
            far = segment_length + half_width
            push_flat_vertex!(vertices, start_point - perp - extension, color, (-half_width, -half_width), QUAD_MODE_CAPPED_LINE, shape)
            push_flat_vertex!(vertices, end_point - perp + extension, color, (far, -half_width), QUAD_MODE_CAPPED_LINE, shape)
            push_flat_vertex!(vertices, end_point + perp + extension, color, (far, half_width), QUAD_MODE_CAPPED_LINE, shape)
            push_flat_vertex!(vertices, start_point + perp - extension, color, (-half_width, half_width), QUAD_MODE_CAPPED_LINE, shape)
            quads += 1
        end
    end
    return quads
end

draw_lines(::RenderBackend, ::LineBatch, ::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0) = nothing

function draw_lines(::NullBackend, batch::LineBatch, ::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)
    discard_line_quads!((v, s) -> push_capped_line_quads!(v, s, batch, anti_aliasing_width))
    return nothing
end

"""
Draw a `LineBatch`, into the flat batch with everything else.
"""
function draw_lines(::GLBackend, batch::LineBatch, projection_matrix::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)
    isempty(batch.points) && return nothing
    flat = begin_flat_quads!(projection_matrix, UInt32(0))
    quads = push_capped_line_quads!(flat.vertices, flat.shapes, batch, resolve_anti_aliasing_width(anti_aliasing_width))
    end_flat_quads!(flat, quads)
    return nothing
end

"""
Draw a grid with specified parameters using the enhanced line shader
"""
function draw_grid(
    plot_bounds::Rectangle,
    x_ticks::Vector{Float32},
    y_ticks::Vector{Float32},
    transform_func::Function,
    color::Vec4{Float32},
    width::Float32,
    line_style::LinePattern,
    projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0
)
    batch = LineBatch()

    # Draw vertical grid lines (constant x, varying y)
    for x_tick in x_ticks
        if x_tick >= plot_bounds.x && x_tick <= plot_bounds.x + plot_bounds.width
            # Transform start and end points
            start_screen_x, start_screen_y = transform_func(x_tick, plot_bounds.y)
            end_screen_x, end_screen_y = transform_func(x_tick, plot_bounds.y + plot_bounds.height)

            grid_points = [Point2f(start_screen_x, start_screen_y), Point2f(end_screen_x, end_screen_y)]
            add_line!(batch, grid_points, color, width, line_style)
        end
    end

    # Draw horizontal grid lines (constant y, varying x)
    for y_tick in y_ticks
        if y_tick >= plot_bounds.y && y_tick <= plot_bounds.y + plot_bounds.height
            # Transform start and end points
            start_screen_x, start_screen_y = transform_func(plot_bounds.x, y_tick)
            end_screen_x, end_screen_y = transform_func(plot_bounds.x + plot_bounds.width, y_tick)

            grid_points = [Point2f(start_screen_x, start_screen_y), Point2f(end_screen_x, end_screen_y)]
            add_line!(batch, grid_points, color, width, line_style)
        end
    end

    # Draw all grid lines
    draw_lines(current_backend(), batch, projection_matrix; anti_aliasing_width=anti_aliasing_width)
end


"""
Draw axes with labels and tick marks using both lines and Text components
Axis lines, tick marks, and labels are positioned at plot edges (left/bottom), not at zero lines
"""
function draw_axes_with_labels(
    plot_bounds::Rectangle,
    x_ticks::Vector{Float32},
    y_ticks::Vector{Float32},
    transform_func::Function,
    screen_bounds_points::Rectangle,
    color::Vec4{Float32},
    width::Float32,
    projection_matrix_points::Mat4{Float32};    # Projection matrix for points, not screen pixels (used for axis lines and tick marks)
    label_size_points::Real=12,
    x_tick_significant_digits::Int=4,
    y_tick_significant_digits::Int=3,
    x_tick_format::AbstractTickFormat=NUMERIC_TICKS,
    y_tick_format::AbstractTickFormat=NUMERIC_TICKS,
    # The labels and offset `tick_label_strings` gives for each axis, when the caller has them:
    # then the formats are not used.
    x_tick_strings::Union{Nothing,Tuple{Vector{String},Float64}}=nothing,
    y_tick_strings::Union{Nothing,Tuple{Vector{String},Float64}}=nothing,
    label_color::Vec4{Float32}=Vec4{Float32}(0.0, 0.0, 0.0, 1.0),
    label_offset_px::Float32=5.0f0,
    axis_color::Vec4{Float32}=Vec4{Float32}(0.0, 0.0, 0.0, 1.0),
    axis_width::Float32=2.0f0,
    tick_length_px::Float32=8.0f0,
    anti_aliasing_width::Float32=1.5f0,
    show_left_axis::Bool=true,
    show_right_axis::Bool=false,
    show_top_axis::Bool=false,
    show_bottom_axis::Bool=true,
    show_x_tick_marks::Bool=true,
    show_y_tick_marks::Bool=true,
    show_x_tick_labels::Bool=true,
    show_y_tick_labels::Bool=true,
    x_label::String="",
    y_label::String="",
    show_x_label::Bool=false,
    show_y_label::Bool=false
)
    # Draw axis lines and tick marks at plot edges
    axis_batch = LineBatch()

    # Draw individual axis lines if enabled
    if show_bottom_axis
        # Bottom edge axis line (horizontal line at bottom of plot)
        bottom_y = plot_bounds.y
        bottom_start_x, bottom_start_y = transform_func(plot_bounds.x, bottom_y)
        bottom_end_x, bottom_end_y = transform_func(plot_bounds.x + plot_bounds.width, bottom_y)
        bottom_axis_points = [Point2f(bottom_start_x, bottom_start_y), Point2f(bottom_end_x, bottom_end_y)]
        add_line!(axis_batch, bottom_axis_points, axis_color, axis_width, SOLID)
    end

    if show_left_axis
        # Left edge axis line (vertical line at left of plot)
        left_x = plot_bounds.x
        left_start_x, left_start_y = transform_func(left_x, plot_bounds.y)
        left_end_x, left_end_y = transform_func(left_x, plot_bounds.y + plot_bounds.height)
        left_axis_points = [Point2f(left_start_x, left_start_y), Point2f(left_end_x, left_end_y)]
        add_line!(axis_batch, left_axis_points, axis_color, axis_width, SOLID)
    end

    if show_right_axis
        # Right edge axis line (vertical line at right of plot)
        right_x = plot_bounds.x + plot_bounds.width
        right_start_x, right_start_y = transform_func(right_x, plot_bounds.y)
        right_end_x, right_end_y = transform_func(right_x, plot_bounds.y + plot_bounds.height)
        right_axis_points = [Point2f(right_start_x, right_start_y), Point2f(right_end_x, right_end_y)]
        add_line!(axis_batch, right_axis_points, axis_color, axis_width, SOLID)
    end

    if show_top_axis
        # Top edge axis line (horizontal line at top of plot)
        top_y = plot_bounds.y + plot_bounds.height
        top_start_x, top_start_y = transform_func(plot_bounds.x, top_y)
        top_end_x, top_end_y = transform_func(plot_bounds.x + plot_bounds.width, top_y)
        top_axis_points = [Point2f(top_start_x, top_start_y), Point2f(top_end_x, top_end_y)]
        add_line!(axis_batch, top_axis_points, axis_color, axis_width, SOLID)
    end

    # Add tick marks for x-axis if enabled
    if show_x_tick_marks
        for x_tick in x_ticks
            if x_tick >= plot_bounds.x && x_tick <= plot_bounds.x + plot_bounds.width
                # Transform tick position to screen coordinates (at bottom edge)
                tick_screen_x, tick_screen_y = transform_func(x_tick, plot_bounds.y)

                # Create small vertical tick mark
                tick_start = Point2f(tick_screen_x, tick_screen_y)
                tick_end = Point2f(tick_screen_x, tick_screen_y - tick_length_px)
                tick_points = [tick_start, tick_end]
                add_line!(axis_batch, tick_points, axis_color, axis_width, SOLID)
            end
        end
    end

    # Add tick marks for y-axis if enabled
    if show_y_tick_marks
        for y_tick in y_ticks
            if y_tick >= plot_bounds.y && y_tick <= plot_bounds.y + plot_bounds.height
                # Transform tick position to screen coordinates (at left edge)
                tick_screen_x, tick_screen_y = transform_func(plot_bounds.x, y_tick)

                # Create small horizontal tick mark
                tick_start = Point2f(tick_screen_x, tick_screen_y)
                tick_end = Point2f(tick_screen_x + tick_length_px, tick_screen_y)
                tick_points = [tick_start, tick_end]
                add_line!(axis_batch, tick_points, axis_color, axis_width, SOLID)
            end
        end
    end

    # Draw the axis lines and tick marks
    draw_lines(current_backend(), axis_batch, projection_matrix_points; anti_aliasing_width=anti_aliasing_width)

    # Get font once for all label rendering — avoids repeated Dict lookups
    font = get_default_font()

    # Tick spacing, for the offset annotations at the bottom of this function
    x_tick_step = length(x_ticks) >= 2 ? x_ticks[2] - x_ticks[1] : nothing
    y_tick_step = length(y_ticks) >= 2 ? y_ticks[2] - y_ticks[1] : nothing

    # Deep zoom: when ticks share a large common value with tiny spacing, that value is factored
    # out as a per-axis offset (drawn once as an annotation) so the tick labels only show the
    # varying part.
    # Formatted for the axis as a whole rather than tick by tick: an axis format may write its
    # labels differently depending on what the other ticks need (see `axis_tick_labels`), and this
    # is the same call `plot_area_insets` measured the label column with.
    x_tick_labels, x_offset = x_tick_strings === nothing ?
                              tick_label_strings(x_ticks, x_tick_significant_digits, x_tick_format) : x_tick_strings
    y_tick_labels, y_offset = y_tick_strings === nothing ?
                              tick_label_strings(y_ticks, y_tick_significant_digits, y_tick_format) : y_tick_strings

    # Draw x-axis labels along the bottom edge (outside plot area) if x-tick labels are enabled
    if show_x_tick_labels
        for (index, x_tick) in enumerate(x_ticks)
            if x_tick >= plot_bounds.x && x_tick <= plot_bounds.x + plot_bounds.width
                tick_screen_x, tick_screen_y = transform_func(x_tick, plot_bounds.y)

                label_text = x_tick_labels[index]

                # Centered under the tick, text top anchored below the tick mark
                label_y = tick_screen_y + tick_length_px + label_offset_px
                draw_text_anchored(font, label_text, tick_screen_x, label_y, label_size_points, projection_matrix_points, label_color;
                    anchor_x=:center, anchor_y=:top)
            end
        end
    end

    # Draw y-axis labels along the left edge (outside plot area) if y-tick labels are enabled.
    widest_y_tick_label = 0.0f0
    if show_y_tick_labels
        for (index, y_tick) in enumerate(y_ticks)
            if y_tick >= plot_bounds.y && y_tick <= plot_bounds.y + plot_bounds.height
                tick_screen_x, tick_screen_y = transform_func(plot_bounds.x, y_tick)

                label_text = y_tick_labels[index]
                widest_y_tick_label = max(widest_y_tick_label,
                    measure_word_width_cached(font, label_text, label_size_points))

                # Right edge anchored left of the tick mark, vertically centered on the tick
                label_x = tick_screen_x - tick_length_px - label_offset_px
                draw_text_anchored(font, label_text, label_x, tick_screen_y, label_size_points, projection_matrix_points, label_color;
                    anchor_x=:right, anchor_y=:middle)
            end
        end
    end

    # Draw the factored-out axis offsets once, inside the plot corners:
    # y offset at the top-left (by the y axis), x offset at the bottom-right
    annotation_pad = 4.0f0
    if show_y_tick_labels && y_offset != 0.0
        corner_x, corner_y = transform_func(plot_bounds.x, plot_bounds.y + plot_bounds.height)
        offset_text = format_axis_offset(y_offset, Float64(y_tick_step))
        draw_text_anchored(font, offset_text, corner_x + annotation_pad, corner_y + annotation_pad, label_size_points, projection_matrix_points, label_color;
            anchor_x=:left, anchor_y=:top)
    end
    if show_x_tick_labels && x_offset != 0.0
        corner_x, corner_y = transform_func(plot_bounds.x + plot_bounds.width, plot_bounds.y)
        offset_text = format_axis_offset(x_offset, Float64(x_tick_step))
        draw_text_anchored(font, offset_text, corner_x - annotation_pad, corner_y - annotation_pad, label_size_points, projection_matrix_points, label_color;
            anchor_x=:right, anchor_y=:bottom)
    end

    # Draw axis labels if enabled
    if show_x_label && !isempty(x_label)
        axis_label_size = label_size_points + 4

        bottom_edge_screen_x, bottom_edge_screen_y = transform_func(plot_bounds.x + plot_bounds.width / 2, plot_bounds.y)
        # Below the tick labels
        x_label_y = bottom_edge_screen_y + tick_length_px + label_offset_px + Float32(label_size_points) + label_offset_px

        draw_label_anchored(font, x_label, bottom_edge_screen_x, x_label_y, axis_label_size, projection_matrix_points, label_color;
            anchor_x=:center, anchor_y=:top)
    end

    if show_y_label && !isempty(y_label)
        # The y-axis label, turned a quarter to read upwards; it may hold `$…$` formulas.
        y_label_style = TextStyle(size_points=label_size_points + 4, color=label_color)  # Style without rotation
        y_label_text = Rotate(MathLabel(y_label; style=y_label_style), rotation_degrees=-90.0f0)
        y_label_width, y_label_height = measure(y_label_text)

        # Position y-axis label centered to the left of the plot, left of tick labels
        left_edge_screen_x, left_edge_screen_y = transform_func(plot_bounds.x, plot_bounds.y + plot_bounds.height / 2)

        # Left of the tick labels, measured from the ones just drawn
        tick_labels_width = show_y_tick_labels ? tick_length_px + label_offset_px + widest_y_tick_label : 0.0f0
        y_label_x = left_edge_screen_x - tick_labels_width - label_offset_px - y_label_width
        y_label_y = left_edge_screen_y - y_label_height / 2.0f0  # Center vertically

        # Render the y-axis label
        interpret_view(y_label_text, y_label_x, y_label_y, y_label_width, y_label_height, projection_matrix_points, Point2f(0.0f0, 0.0f0), Size(0.0f0, 0.0f0))
    end
end
