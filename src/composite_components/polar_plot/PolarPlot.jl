include("polar_transform.jl")
include("polar_style.jl")
include("polar_state.jl")
include("polar_axes.jl")

struct PolarPlotView <: AbstractView
    elements::Vector{<:AbstractPlotElement}  # Using unified plot elements
    state::PolarState
    style::PolarStyle
    on_state_change::StateCallback{PolarState}
    on_element_hover::Union{FunctionWrapper{Nothing,Tuple{Any}},Nothing}  # Callback(idx::Union{Int,Nothing}) when hover changes
end

"""
Create a polar plot component.

# Arguments
- `elements`: Vector of polar plot elements (lines, scatter, etc.)
- `style`: PolarStyle for appearance customization
- `state`: PolarState for coordinate system configuration
- `on_state_change`: Callback function when state changes

# Example
```julia
theta = range(0, 2π, length=100)
r = 1 .+ 0.5 .* cos.(5 .* theta)

polar_plot = PolarPlot(
    [PolarLine(r, theta, color=Vec4f(0.0, 0.5, 1.0, 1.0))],
    PolarStyle(),
    PolarState(theta_start=Float32(π/2))  # 0° points up
)
```
"""
function PolarPlot(
    elements::Vector{<:AbstractPlotElement},
    style::PolarStyle=PolarStyle(),
    state::PolarState=PolarState(),
    on_state_change=(new_state) -> nothing;
    on_element_hover=nothing
)::PolarPlotView
    # Auto-scale r_max if enabled and elements exist
    if state.auto_scale_r && !isempty(elements)
        max_r = 0.0f0
        for element in elements
            if isa(element, LinePlotElement)
                max_r = max(max_r, maximum(element.y_data))  # y_data = r
            elseif isa(element, ScatterPlotElement)
                max_r = max(max_r, maximum(element.y_data))  # y_data = r
            elseif isa(element, StemPlotElement)
                max_r = max(max_r, maximum(element.y_data))  # y_data = r
            end
        end

        # Add 10% padding to max radius
        max_r *= 1.1f0
        state = PolarState(state; r_max=max_r, auto_scale_r=false)
    end

    return PolarPlotView(elements, state, style,
        wrap_callback(StateCallback{PolarState}, on_state_change),
        on_element_hover === nothing ? nothing : wrap_callback(FunctionWrapper{Nothing,Tuple{Any}}, on_element_hover))
end

function measure(view::PolarPlotView)::Tuple{Float32,Float32}
    # Prefer square aspect ratio, take all available space
    return (Inf32, Inf32)
end

function apply_layout(view::PolarPlotView, x::Float32, y::Float32, width::Float32, height::Float32)
    return (x, y, width, height)
end

function interpret_view(
    view::PolarPlotView,
    x_points::Float32,
    y_points::Float32,
    width_points::Float32,
    height_points::Float32,
    projection_matrix::Mat4{Float32},
    cursor_position::Point2f,
    window_size::Size
)
    # A vector backend has no texture to cache or blit, and content rendered into the cache's
    # framebuffer would land at that framebuffer's origin. Draw straight to the destination
    # instead (see `vector_output`).
    if vector_output(current_backend())
        draw_plot_background(view.style.background_color, x_points, y_points, width_points, height_points, projection_matrix)
        render_polar_content(view, x_points, y_points, width_points, height_points, projection_matrix)
        return
    end

    # Get DPI scaling to convert logical points to pixel coordinates
    scale_factor = render_scale()

    # The framebuffer is rendered in pixel coordinates to get the highest quality
    cache_width_pixels, cache_height_pixels = render_cache_pixel_size(width_points, height_points, scale_factor)

    if cache_width_pixels <= 0 || cache_height_pixels <= 0
        return
    end

    # Get plot render cache
    cache = get_render_cache(view.state.cache_id)

    # Generate content hash
    content_hash = hash((view.elements, view.state, view.style))
    bounds_points = (x_points, y_points, width_points, height_points)
    bounds_pixels = (Float32(x_points) * scale_factor, Float32(y_points) * scale_factor, Float32(cache_width_pixels), Float32(cache_height_pixels))

    # Check if we need to redraw
    needs_redraw = should_invalidate_cache(cache, content_hash, bounds_pixels)

    if needs_redraw || !cache.is_valid
        if cache.framebuffer === nothing || cache.cache_width != cache_width_pixels || cache.cache_height != cache_height_pixels
            (framebuffer, color_texture, depth_texture) = create_render_framebuffer(cache_width_pixels, cache_height_pixels; with_depth=false)
            update_cache!(cache, framebuffer, color_texture, depth_texture, content_hash, bounds_pixels)
        else
            update_cache!(cache, cache.framebuffer, cache.color_texture, cache.depth_texture, content_hash, bounds_pixels)
        end

        # Render to framebuffer
        render_polar_plot_to_framebuffer(view, cache, width_points, height_points, projection_matrix)
    end

    if cache.is_valid && cache.color_texture !== nothing && cache_width_pixels > 0 && cache_height_pixels > 0
        draw_cached_texture(current_backend(), cache.color_texture, x_points, y_points, width_points, height_points, projection_matrix)
    end
end

function render_polar_plot_to_framebuffer(
    view::PolarPlotView,
    cache::RenderCache,
    width_points::Float32,
    height_points::Float32,
    projection_matrix::Mat4{Float32}
)
    push_framebuffer!(cache.framebuffer)
    push_viewport!(Int32(0), Int32(0), cache.cache_width, cache.cache_height)

    try
        # Clear framebuffer
        bg = view.style.background_color
        clear_color_buffer(bg[1], bg[2], bg[3], bg[4]; depth=true)

        # Create framebuffer-specific projection matrix in points
        fb_projection = get_orthographic_matrix(0.0f0, width_points, height_points, 0.0f0, -1.0f0, 1.0f0)

        # Render content
        render_polar_content(view, 0.0f0, 0.0f0, width_points, height_points, fb_projection)
    finally
        pop_viewport!()
        pop_framebuffer!()
    end
end

"""
    polar_plot_circle(view, x, y, width, height) -> (center_x, center_y, radius)

The outer circle: as large as fits once the angle labels outside it have room. A label is centred
`POLAR_ANGLE_LABEL_OFFSET` beyond the circle, so it reaches that plus half its width across and half
its height up and down; the room is measured from the labels drawn, on every side alike.
"""
function polar_plot_circle(view::PolarPlotView, x::Float32, y::Float32, width::Float32, height::Float32)
    style = view.style
    room_x = room_y = style.show_outer_circle ? style.outer_circle_width / 2.0f0 : 0.0f0
    if style.show_angular_labels
        font = get_font(TextStyle(size_points=style.label_size_points))
        labels = [polar_angle_label_text(angle, view.state.angular_label_format) for angle in polar_spoke_angles(view.state)]
        widest = isempty(labels) ? 0.0f0 :
                 maximum(measure_word_width_cached(font, label, style.label_size_points) for label in labels)
        room_x = max(room_x, POLAR_ANGLE_LABEL_OFFSET + widest / 2.0f0)
        # A line of text is 1.3 of its size tall, as the Cartesian plot measures its tick rows.
        room_y = max(room_y, POLAR_ANGLE_LABEL_OFFSET + 1.3f0 * Float32(style.label_size_points) / 2.0f0)
    end
    radius = max(0.0f0, min(width - 2.0f0 * room_x, height - 2.0f0 * room_y) / 2.0f0)
    return (x + width / 2.0f0, y + height / 2.0f0, radius)
end

function render_polar_content(
    view::PolarPlotView,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32,
    projection_matrix::Mat4{Float32}
)
    state = view.state
    style = view.style
    elements = view.elements

    center_x, center_y, max_plot_radius = polar_plot_circle(view, x, y, width, height)
    max_plot_radius > 0.0f0 || return

    # Create transform from polar data coordinates to screen coordinates
    function polar_data_to_screen(r::Float32, theta::Float32)::Tuple{Float32,Float32}
        # Normalize theta to [0, 2π) to handle negative angles seamlessly
        theta_normalized = mod2pi(theta)

        # Check if theta is within visible range
        theta_min, theta_max = state.theta_range
        if theta_normalized < theta_min || theta_normalized > theta_max
            return (NaN32, NaN32)  # Outside visible range
        end

        # Cull values outside radial range
        if r > state.r_max
            return (NaN32, NaN32)  # Outside visible range (beyond r_max)
        end

        # Clamp values below r_min to center (r_min)
        r_clamped = max(r, state.r_min)

        # Normalize radius to screen radius
        r_normalized = (r_clamped - state.r_min) / (state.r_max - state.r_min)
        screen_radius = r_normalized * max_plot_radius

        # Convert to Cartesian screen coordinates (use normalized theta)
        return polar_to_cartesian(
            screen_radius,
            theta_normalized,
            state.theta_start,
            state.theta_direction,
            center_x,
            center_y
        )
    end

    # Draw radial grid circles
    if style.show_radial_grid
        radii = Float32[max_plot_radius * i / state.num_radial_circles for i in 1:state.num_radial_circles]
        draw_radial_circles(
            center_x,
            center_y,
            radii,
            style.radial_grid_color,
            style.radial_grid_width,
            projection_matrix;
            anti_aliasing_width=style.anti_aliasing_width
        )
    end

    # Draw angular ticks on radial circles
    if style.show_angular_ticks
        radii = Float32[max_plot_radius * i / state.num_radial_circles for i in 1:state.num_radial_circles]
        draw_angular_ticks(
            center_x,
            center_y,
            radii,
            state.theta_start,
            state.theta_direction,
            style.angular_tick_size,
            style.angular_tick_color,
            style.angular_tick_width,
            projection_matrix;
            anti_aliasing_width=style.anti_aliasing_width
        )
    end

    # Draw angular grid lines
    if style.show_angular_grid
        angles = polar_spoke_angles(state)

        draw_angular_lines(
            center_x,
            center_y,
            max_plot_radius,
            angles,
            state.theta_start,
            state.theta_direction,
            style.angular_grid_color,
            style.angular_grid_width,
            projection_matrix;
            anti_aliasing_width=style.anti_aliasing_width
        )
    end

    # Draw radial ticks on outer circle
    if style.show_radial_ticks
        angles = polar_spoke_angles(state)

        draw_radial_ticks(
            center_x,
            center_y,
            max_plot_radius,
            angles,
            state.theta_start,
            state.theta_direction,
            style.radial_tick_size,
            style.radial_tick_color,
            style.radial_tick_width,
            projection_matrix;
            anti_aliasing_width=style.anti_aliasing_width
        )
    end

    # Draw outer circle
    if style.show_outer_circle
        draw_radial_circles(
            center_x,
            center_y,
            Float32[max_plot_radius],
            style.outer_circle_color,
            style.outer_circle_width,
            projection_matrix;
            anti_aliasing_width=style.anti_aliasing_width
        )
    end

    # The unit disc (`polar_unit_point`) onto the plot's circle: a uniform scale and a shift, so traces
    # keep their points on the GPU in unit-disc coordinates and a resize only changes two uniforms.
    unit_to_screen = PlotTransform(Point2f(max_plot_radius, max_plot_radius), Point2f(center_x, center_y),
        Rectangle(center_x - max_plot_radius, center_y - max_plot_radius, 2.0f0 * max_plot_radius, 2.0f0 * max_plot_radius))

    # Draw plot elements
    for element in elements
        # Skip muted elements
        if !element.muted
            draw_polar_element(element, polar_data_to_screen, unit_to_screen, projection_matrix, style, state)
        end
    end

    # Draw labels
    if style.show_radial_labels
        radii = Float32[max_plot_radius * i / state.num_radial_circles for i in 1:state.num_radial_circles]
        draw_radial_labels(
            center_x,
            center_y,
            radii,
            state.r_min,
            state.r_max,
            state.theta_start,
            style.label_color,
            style.label_size_points,
            style.radial_significant_digits,
            projection_matrix
        )
    end

    if style.show_angular_labels
        angles = polar_spoke_angles(state)

        draw_angular_labels(
            center_x,
            center_y,
            max_plot_radius,
            angles,
            state.theta_start,
            state.theta_direction,
            state.angular_label_format,
            style.label_color,
            style.label_size_points,
            projection_matrix
        )
    end
end

"""
Draw a polar element by converting polar coordinates to Cartesian screen coordinates.
"""
function draw_polar_element(
    element::LinePlotElement,
    polar_to_screen::Function,
    unit_to_screen::PlotTransform,
    projection_matrix::Mat4{Float32},
    style::PolarStyle,
    state::PolarState
)
    r_data = element.y_data      # y_data = r
    theta_data = element.x_data  # x_data = theta
    length(r_data) >= 2 && length(r_data) == length(theta_data) || return nothing

    # The points live on the GPU in unit-disc coordinates, keyed by the data and the radial and
    # angular view they were mapped under; the circle they are drawn on is the transform's. The
    # CPU copy is the hover test's (`polar_trace_points`).
    key, points = polar_trace_points(r_data, theta_data, state)
    draw_width = element.hovered ? element.hover_width : element.width
    draw_cached_polyline(current_backend(), key, () -> points,
        unit_to_screen, element.color, draw_width, element.line_style, element.line_cap, projection_matrix;
        progress_scale=unit_to_screen.scale[1], anti_aliasing_width=style.anti_aliasing_width)
    return nothing
end

function draw_polar_element(
    element::ScatterPlotElement,
    polar_to_screen::Function,
    unit_to_screen::PlotTransform,
    projection_matrix::Mat4{Float32},
    style::PolarStyle,
    state::PolarState
)
    # Convert polar data to Cartesian screen coordinates, filtering out NaN values
    x_screen = Float32[]
    y_screen = Float32[]

    for i in 1:length(element.y_data)  # y_data = r
        x, y = polar_to_screen(element.y_data[i], element.x_data[i])  # x_data = theta
        # Skip NaN values (culled or out-of-range points)
        if !isnan(x) && !isnan(y)
            push!(x_screen, x)
            push!(y_screen, y)
        end
    end

    # Use identity transform since we're already in screen coordinates
    identity_transform(x, y) = (x, y)

    # Draw markers
    if length(x_screen) >= 1
        draw_scatter_plot(
            x_screen,
            y_screen,
            identity_transform,
            element.fill_color,
            element.border_color,
            element.marker_size,
            element.border_width,
            element.marker_type,
            projection_matrix;
            anti_aliasing_width=style.anti_aliasing_width
        )
    end
end

function draw_polar_element(
    element::StemPlotElement,
    polar_to_screen::Function,
    unit_to_screen::PlotTransform,
    projection_matrix::Mat4{Float32},
    style::PolarStyle,
    state::PolarState
)
    # Clamp baseline radius to the visible radial range
    stem_origin_r = clamp(element.baseline, state.r_min, state.r_max)

    # Each stem's two ends in unit-disc coordinates, back to back, for one instanced draw; and the
    # in-range tips on screen for the markers.
    stem_points = Point2f[]
    marker_x_screen = Float32[]
    marker_y_screen = Float32[]

    for i in 1:length(element.y_data)  # y_data = r
        r = element.y_data[i]
        theta = element.x_data[i]

        # Skip if theta is out of the visible angular range
        origin = polar_unit_point(stem_origin_r, theta, state)
        isnan(origin[1]) && continue

        # Clamp the tip radius to r_max so the stem is drawn up to the boundary
        # even when the data point is outside the visible radial range.
        tip = polar_unit_point(clamp(r, state.r_min, state.r_max), theta, state)
        isnan(tip[1]) && continue  # shouldn't happen after clamping, but guard
        push!(stem_points, origin, tip)

        # Only draw the marker when the tip is within the visible radial range
        if r >= state.r_min && r <= state.r_max
            tip_x, tip_y = apply_transform(unit_to_screen, tip[1], tip[2])
            push!(marker_x_screen, tip_x)
            push!(marker_y_screen, tip_y)
        end
    end

    if !isempty(stem_points)
        key = hash((polyline_data_hash(element.x_data, element.y_data), :polar_stems, element.baseline,
            polar_view_key(state)))
        draw_polyline_segments(current_backend(), stem_points, key, unit_to_screen, element.line_color,
            element.line_width, element.line_cap, projection_matrix; anti_aliasing_width=style.anti_aliasing_width)
    end

    # Markers are drawn in screen coordinates.
    identity_transform(x, y) = (x, y)

    # Draw markers for all in-range data points
    if !isempty(marker_x_screen)
        draw_scatter_plot(
            marker_x_screen,
            marker_y_screen,
            identity_transform,
            element.fill_color,
            element.border_color,
            element.marker_size,
            element.border_width,
            element.marker_type,
            projection_matrix;
            anti_aliasing_width=style.anti_aliasing_width
        )
    end
end

function _detect_polar_line_hover(
    view::PolarPlotView,
    mouse_state::InputState,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32
)
    style = view.style
    state = view.state

    center_x, center_y, max_plot_radius = polar_plot_circle(view, x, y, width, height)

    mouse_x = Float32(mouse_state.x)
    mouse_y = Float32(mouse_state.y)

    # Only update hover when mouse is within the plot area
    if !(max_plot_radius > 0.0f0 &&
        mouse_x >= x && mouse_x <= x + width &&
        mouse_y >= y && mouse_y <= y + height)
        return
    end

    # Measured on the unit disc the traces are drawn from (`polar_trace_points`): only the cursor is
    # mapped, and the map onto the circle is a uniform scale, so distances scale by the radius.
    cursor_x = (mouse_x - center_x) / max_plot_radius
    cursor_y = (mouse_y - center_y) / max_plot_radius

    hover_threshold = 8.0f0
    best_dist = hover_threshold / max_plot_radius
    new_hover_idx::Union{Int,Nothing} = nothing

    for (i, elem) in enumerate(view.elements)
        if elem isa LinePlotElement && !elem.muted && length(elem.x_data) >= 2 &&
            length(elem.x_data) == length(elem.y_data)
            # x_data = theta, y_data = r
            _, points = polar_trace_points(elem.y_data, elem.x_data, state)
            min_d = Inf32
            @inbounds for j in 1:(length(points)-1)
                a = points[j]
                b = points[j+1]
                # A NaN point is a gap, and every comparison with NaN is false.
                d = _point_to_segment_dist(cursor_x, cursor_y, a[1], a[2], b[1], b[2])
                d < min_d && (min_d = d)
            end
            if min_d < best_dist
                best_dist = min_d
                new_hover_idx = i
            end
        end
    end

    current_hover_idx = findfirst(e -> e.hovered, view.elements)
    if new_hover_idx !== current_hover_idx
        view.on_element_hover(new_hover_idx)
    end
end

function detect_click(
    view::PolarPlotView,
    mouse_state::InputState,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32,
    parent_z::Int32
)::Union{ClickResult,Nothing}
    z = Int32(parent_z + 1)

    # Hover detection over line traces (transparent — does not consume click)
    if view.on_element_hover !== nothing
        _detect_polar_line_hover(view, mouse_state, x, y, width, height)
    end

    over_plot = hit_test(x, y, width, height, Float32(mouse_state.x), Float32(mouse_state.y))

    # A pinch zooms: spreading the fingers brings r_max in, so the pattern grows.
    if is_pinching(mouse_state) && over_plot
        step = pinch_zoom_factor(mouse_state) - 1.0f0
        return ClickResult(z, () -> handle_scroll_zoom(view, step, true, false))
    end

    # Ctrl/Cmd + scroll moves r_max, Shift + scroll r_min: scrolling up raises the limit.
    if mouse_state.scroll_y != 0.0f0 && over_plot
        is_ctrl = is_command_key(mouse_state.modifier_keys)
        is_shift = mouse_state.modifier_keys.shift
        if is_ctrl || is_shift
            step = 1.0f0 - scroll_zoom_factor(mouse_state)
            return ClickResult(z, () -> handle_scroll_zoom(view, step, is_ctrl, is_shift))
        end
    end

    # A double-click hands the radial range back to auto-scaling, undoing every zoom and pan.
    if mouse_state.was_double_clicked[LeftButton] &&
        inside_component(view, x, y, width, height, Float32(mouse_state.x), Float32(mouse_state.y))
        return ClickResult(z, () -> view.on_state_change(reset_polar_view(view.state)))
    end

    # Check for middle mouse button drag (pan functionality)
    if mouse_state.is_dragging[MiddleButton]
        if mouse_state.drag_start_position[MiddleButton] !== nothing
            # Check if drag started inside plot bounds
            drag_start = mouse_state.drag_start_position[MiddleButton]
            drag_start_x = Float32(drag_start[1]) - x
            drag_start_y = Float32(drag_start[2]) - y

            if drag_start_x >= 0 && drag_start_x <= width && drag_start_y >= 0 && drag_start_y <= height
                pan_action() = handle_middle_button_pan(view, mouse_state, x, y, width, height)
                return ClickResult(z, () -> pan_action())
            end
        end
    elseif view.state.drag_start_radius !== nothing
        # Reset drag state when middle button is released
        new_state = PolarState(view.state; drag_start_radius=nothing, is_dragging=false)
        view.on_state_change(new_state)
    end

    return nothing
end

"""
Move the radial limits by `delta_factor` of the current span (positive raises them): `r_max` if
`adjust_r_max`, `r_min` if `adjust_r_min`. A zoom gesture supplies the fraction — about a tenth per
wheel notch, as far as a trackpad swiped or a pinch spread.
"""
function handle_scroll_zoom(
    view::PolarPlotView,
    delta_factor::Float32,
    adjust_r_max::Bool,
    adjust_r_min::Bool
)

    current_state = view.state
    r_range = current_state.r_max - current_state.r_min
    delta = r_range * delta_factor

    new_r_min = current_state.r_min
    new_r_max = current_state.r_max

    if adjust_r_max
        # Ctrl/Cmd + scroll: adjust r_max (outer limit)
        new_r_max = current_state.r_max + delta
        # Ensure r_max stays above r_min
        new_r_max = max(new_r_max, current_state.r_min + 0.01f0)
    end

    if adjust_r_min
        # Shift + scroll: adjust r_min (inner limit)
        new_r_min = current_state.r_min + delta
        # Ensure r_min stays below r_max
        new_r_min = min(new_r_min, current_state.r_max - 0.01f0)
    end

    # Create new state with updated radial bounds
    new_state = PolarState(current_state;
        r_min=new_r_min,
        r_max=new_r_max,
        auto_scale_r=false  # Disable auto_scale when user zooms
    )

    # Notify callback for state management
    view.on_state_change(new_state)
end

function handle_middle_button_pan(
    view::PolarPlotView,
    mouse_state::InputState,
    plot_x::Float32,
    plot_y::Float32,
    plot_width::Float32,
    plot_height::Float32
)
    # Get current plot state
    current_state = view.state

    # Calculate plot center and maximum plot radius
    center_x, center_y, max_plot_radius = polar_plot_circle(view, plot_x, plot_y, plot_width, plot_height)

    # Get current mouse position
    current_mouse_x = Float32(mouse_state.x)
    current_mouse_y = Float32(mouse_state.y)

    # Calculate current radius from center (in screen pixels)
    dx = current_mouse_x - center_x
    dy = current_mouse_y - center_y
    current_screen_radius = sqrt(dx * dx + dy * dy)

    # Convert screen radius to data radius
    current_data_radius = current_state.r_min + (current_screen_radius / max_plot_radius) * (current_state.r_max - current_state.r_min)

    if mouse_state.is_dragging[MiddleButton] && !current_state.is_dragging
        # Drag just started - store the data radius at drag start
        new_state = PolarState(current_state;
            is_dragging=true,
            drag_start_radius=current_data_radius
        )
        view.on_state_change(new_state)
        return
    end

    # Handle ongoing drag - adjust r_min and r_max based on radial movement
    if mouse_state.is_dragging[MiddleButton] && current_state.is_dragging && !isnothing(current_state.drag_start_radius)
        # Calculate radial offset: positive means dragging outward, negative means inward
        radial_offset = current_state.drag_start_radius - current_data_radius

        # Apply offset to both r_min and r_max to pan radially
        new_r_min = current_state.r_min + radial_offset
        new_r_max = current_state.r_max + radial_offset

        # Create new state with updated radial bounds
        new_state = PolarState(current_state;
            r_min=new_r_min,
            r_max=new_r_max,
            auto_scale_r=false  # Disable auto_scale during drag
        )

        # Update the plot state
        view.on_state_change(new_state)
    end
end
