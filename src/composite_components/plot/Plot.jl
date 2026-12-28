abstract type AbstractPlotElement end

include("tick_format.jl")
include("utilities.jl")
include("plot_style.jl")
include("plot_state.jl")

include("shaders/marker.jl")
include("shaders/texture.jl")
include("shaders/polyline.jl")
include("shaders/cached_fill.jl")
include("shaders/instanced_marker.jl")

"""
Initialize the plot shader programs (must be called after OpenGL context is created)
"""
function initialize_plot_shaders()
    polyline_prog[] = GL.Program(polyline_vertex_shader, polyline_fragment_shader)
    cached_fill_prog[] = GL.Program(cached_fill_vertex_shader, cached_fill_fragment_shader)
    instanced_marker_prog[] = GL.Program(instanced_marker_vertex_shader, instanced_marker_fragment_shader)
    marker_prog[] = GL.Program(marker_vertex_shader, marker_fragment_shader)
    plot_image_prog[] = GL.Program(image_plot_vertex_shader, image_plot_fragment_shader)
    # A 3D plot's textured globe (`plot3/globe_texture_draw.jl`).
    initialize_globe_shader()
    # A 3D plot's depth-buffered geometry (`plot3/plot3_gpu_draw.jl`).
    initialize_plot3_shaders()
end


include("draw/line_draw.jl")
include("draw/marker_draw.jl")
include("draw/texture_draw.jl")
include("draw/polyline_draw.jl")
include("draw/fill_buffer.jl")
include("draw/instanced_marker_draw.jl")
include("draw/mesh_draw.jl")

include("elements/line_plot.jl")
include("elements/scatter_plot.jl")
include("elements/stem_plot.jl")
include("elements/heatmap.jl")
include("elements/mesh.jl")
include("elements/vector_plot.jl")
include("elements/colorbar.jl")
include("elements/area.jl")
include("elements/text_annotation.jl")
include("elements/bus_plot.jl")
include("elements/rectangles.jl")

# Polar coordinate constructors
include("elements/line_plot_polar.jl")
include("elements/scatter_plot_polar.jl")
include("elements/stem_plot_polar.jl")

include("Legend.jl")


struct PlotView <: AbstractView
    elements::Vector{AbstractPlotElement}
    state::PlotState
    style::PlotStyle
    on_state_change::StateCallback{PlotState}
    on_element_hover::Union{Callback{Nothing,Tuple{Any}},Nothing}  # Callback(idx::Union{Int,Nothing}) when hovered element changes
end

"""
Plot component.
"""
function Plot(
    elements::Vector{<:AbstractPlotElement},
    style::PlotStyle=PlotStyle(),
    state::PlotState=PlotState(),
    on_state_change::F=(new_state) -> nothing;
    on_element_hover::H=nothing
)::PlotView where {F,H}  # `F`, `H`: an argument only passed on is compiled for `Function` otherwise
    # If state has no initial bounds and auto_scale is true, calculate bounds from elements
    if isnothing(state.initial_bounds) && state.auto_scale && !isempty(elements)
        calculated_bounds = calculate_bounds_from_elements(Vector{AbstractPlotElement}(elements))
        state = PlotState(state; initial_bounds=calculated_bounds)
    end
    return PlotView(Vector{AbstractPlotElement}(elements), state, style,
        wrap_callback(StateCallback{PlotState}, on_state_change),
        on_element_hover === nothing ? nothing : wrap_callback(Callback{Nothing,Tuple{Any}}, on_element_hover))
end

function measure(view::PlotView)::Tuple{Float32,Float32}
    # Default: take all available space
    return (Inf32, Inf32)
end

function apply_layout(view::PlotView, x::Float32, y::Float32, width::Float32, height::Float32)
    return (x, y, width, height)
end

"""
Whether `Plot` and `PolarPlot` draw into a framebuffer of their own and blit it (`true`), or
draw straight into the frame every time it is drawn (`false`). A switch for measuring the cache.
"""
const PLOT_RENDER_CACHE = Ref(true)

function interpret_view(view::PlotView, x_points::Float32, y_points::Float32, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # A vector backend has no texture to cache or blit, and content rendered into the cache's
    # framebuffer would land at that framebuffer's origin. Draw straight to the destination
    # instead; the background, which the framebuffer path gets from its clear, becomes an
    # explicit rectangle.
    if vector_output(current_backend()) || !PLOT_RENDER_CACHE[]
        draw_plot_background(view.style.background_color, x_points, y_points, width_points, height_points, projection_matrix)
        render_plot_content(view, x_points, y_points, width_points, height_points, projection_matrix)
        return
    end

    # Get DPI scaling to convert logical points to pixel coordinates
    scale_factor = render_scale()

    # The framebuffer is rendered in pixel coordinates to get the highest quality.
    cache_width_pixels, cache_height_pixels = render_cache_pixel_size(width_points, height_points, scale_factor)

    bounds_points = (x_points, y_points, width_points, height_points)
    bounds_pixels = (Float32(x_points) * scale_factor, Float32(y_points) * scale_factor, Float32(cache_width_pixels), Float32(cache_height_pixels))

    # Ensure minimum cache size to avoid zero-sized framebuffers
    if cache_width_pixels <= 0 || cache_height_pixels <= 0
        return  # Skip rendering if size is invalid
    end

    # Get plot render cache using state's cache ID
    cache = get_render_cache(view.state.cache_id)

    # Generate content hash for this plot (same approach as PolarPlot)
    # With what has arrived in the background since (a map's tiles), which changes the picture
    # without changing anything handed in.
    content_hash = hash((plot_elements_hash(view.elements), view.state, view.style, PLOT_ASYNC_GENERATION[]))

    # Check if we need to invalidate cache
    needs_redraw = should_invalidate_cache(cache, content_hash, bounds_pixels)

    if needs_redraw || !cache.is_valid
        if cache.framebuffer === nothing || cache.cache_width != cache_width_pixels || cache.cache_height != cache_height_pixels
            (framebuffer, color_texture, depth_texture) = create_render_framebuffer(cache_width_pixels, cache_height_pixels; with_depth=false)

            # Update cache with new framebuffer and content hash
            update_cache!(cache, framebuffer, color_texture, depth_texture, content_hash, bounds_pixels)
        else
            # Update cache with existing framebuffer and new content hash
            update_cache!(cache, content_hash, bounds_pixels)
        end

        # Render to framebuffer
        render_plot_to_framebuffer(view, cache, width_points, height_points, projection_matrix)
    end

    if cache.is_valid && cache.color_texture !== nothing && cache_width_pixels > 0 && cache_height_pixels > 0 # TODO this seems to be the same check as above
        draw_cached_texture(current_backend(), cache.color_texture, x_points, y_points, width_points, height_points, projection_matrix)
    end
end

"""
Fill a component's rectangle with its background colour.

The framebuffer paths get this from `clear_color_buffer` on their own render target; a vector
backend draws content directly into the page, where a clear would mean the whole document, so
the background has to be an explicit shape.
"""
function draw_plot_background(background_color, x_points::Float32, y_points::Float32,
    width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32})

    # Styles disagree on whether a colour is a `Vec4` or a plain tuple, so normalize rather than
    # dispatching on either.
    color = Vec4{Float32}(background_color[1], background_color[2], background_color[3], background_color[4])
    color[4] <= 0.0f0 && return nothing

    draw_rectangle(
        current_backend(),
        generate_rectangle_vertices(x_points, y_points, width_points, height_points),
        color,
        projection_matrix
    )
    return nothing
end

function render_plot_to_framebuffer(view::PlotView, cache::RenderCache, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32})
    state = view.state
    style = view.style
    elements = view.elements

    # Push current framebuffer and viewport onto stacks
    push_framebuffer!(cache.framebuffer)
    push_viewport!(Int32(0), Int32(0), cache.cache_width, cache.cache_height)

    try
        # Clear framebuffer
        clear_color_buffer(style.background_color[1], style.background_color[2], style.background_color[3], style.background_color[4]; depth=true)

        # Create framebuffer-specific projection matrix
        fb_projection = get_orthographic_matrix(0.0f0, width_points, height_points, 0.0f0, -1.0f0, 1.0f0)

        # Render plot content to framebuffer
        render_plot_content(view, 0.0f0, 0.0f0, width_points, height_points, fb_projection)
    finally
        # Always restore previous framebuffer and viewport, even if there's an exception
        pop_viewport!()
        pop_framebuffer!()
    end
end

# Axis rendering constants shared by inset computation and label drawing
const TICK_LENGTH_PX = 8.0f0
const TICK_LABEL_OFFSET_PX = 5.0f0

"""
    plot_area_insets(view::PlotView, width, height)::NTuple{4,Float32}

Compute the `(left, top, right, bottom)` insets between the component bounds and
the plot area: the space the
tick labels need is measured from the actual label strings for the current view
bounds (via `tick_label_strings`, the same formatting the axis renderer draws),
so the reserved columns always fit exactly.
"""
function plot_area_insets(view::PlotView, width::Float32, height::Float32)::NTuple{4,Float32}
    left, top, right, bottom, _, _ = plot_layout(view, width, height)
    return (left, top, right, bottom)
end

# Without a size, the insets of a plot large enough for the full set of ticks.
plot_area_insets(view::PlotView)::NTuple{4,Float32} = plot_area_insets(view, 1.0f6, 1.0f6)

"""
    plot_layout(view, width, height) -> (left, top, right, bottom, x_tick_count, y_tick_count)

[`plot_area_insets`](@ref) and the tick counts that keep neighbouring tick labels apart on a plot of
this size ([`fitted_tick_count`](@ref)), so a small plot gets fewer, coarser ticks rather than labels
written over each other. The counts are asked of `generate_tick_positions` with the displayed bounds.
"""
function plot_layout(view::PlotView, width::Float32, height::Float32)
    style = view.style
    font = get_default_font()
    line_height = Float32(style.label_size_points)
    tick_text_height = line_height * 1.3f0 + 2.0f0
    # An axis name is a line of text, or more where a formula in it reaches further (`MathLabel.jl`).
    title_height(name) = max(Float32(style.label_size_points + 4) * 1.3f0,
        label_height(label_metrics(font, name, style.label_size_points + 4)))
    x_title_height = title_height(style.x_label)
    y_title_height = title_height(style.y_label)

    effective_bounds = get_effective_bounds(view.state, view.elements)

    # The y axis spans the height less the x labels' rows, known before any tick is chosen.
    y_low, y_high = effective_bounds.y, effective_bounds.y + effective_bounds.height
    x_rows = (style.show_x_tick_labels ? TICK_LENGTH_PX + TICK_LABEL_OFFSET_PX + tick_text_height : 0.0f0) +
             (style.show_x_label && !isempty(style.x_label) ? x_title_height + TICK_LABEL_OFFSET_PX : 0.0f0)
    y_span = height - x_rows - tick_text_height / 2.0f0
    y_tick_count = style.show_y_tick_labels ?
        fitted_tick_count(style.y_tick_format, y_low, y_high, y_span, _ -> line_height * 1.3f0) : 8

    left = 0.0f0
    if style.show_y_tick_labels
        y_ticks = generate_tick_positions(effective_bounds.y, effective_bounds.y + effective_bounds.height, y_tick_count; format=style.y_tick_format)
        y_labels, _ = tick_label_strings(y_ticks, style.y_tick_significant_digits, style.y_tick_format)
        widest = isempty(y_labels) ? 0.0f0 :
                 maximum(measure_word_width_cached(font, label, style.label_size_points) for label in y_labels)
        left += TICK_LENGTH_PX + TICK_LABEL_OFFSET_PX + widest
    end
    if style.show_y_label && !isempty(style.y_label)
        left += y_title_height + TICK_LABEL_OFFSET_PX
    end

    bottom = 0.0f0
    if style.show_x_tick_labels
        bottom += TICK_LENGTH_PX + TICK_LABEL_OFFSET_PX + tick_text_height
    end
    if style.show_x_label && !isempty(style.x_label)
        bottom += x_title_height + TICK_LABEL_OFFSET_PX
    end

    # Keep the topmost y tick label and the outermost x tick labels from clipping: x labels are
    # centered under their tick, so half the widest label can stick out at either end — on the left
    # too, where only y tick labels would otherwise have made room. A plot ticked but not labelled
    # reserves the same room, so a column of plots sharing an x axis, labelled only under the lowest,
    # keeps one width.
    top = style.show_y_tick_labels ? tick_text_height / 2.0f0 : 0.0f0
    right = 0.0f0
    x_tick_count = 8
    if style.show_x_tick_labels || style.show_x_ticks
        x_low, x_high = effective_bounds.x, effective_bounds.x + effective_bounds.width
        widest_label(ticks) = begin
            labels, _ = tick_label_strings(ticks, style.x_tick_significant_digits, style.x_tick_format)
            isempty(labels) ? 0.0f0 : maximum(measure_word_width_cached(font, label, style.label_size_points) for label in labels)
        end
        if style.show_x_tick_labels
            x_tick_count = fitted_tick_count(style.x_tick_format, x_low, x_high, width - left, widest_label)
        end
        x_ticks = generate_tick_positions(x_low, x_high, x_tick_count; format=style.x_tick_format)
        x_labels, _ = tick_label_strings(x_ticks, style.x_tick_significant_digits, style.x_tick_format)
        widest = isempty(x_labels) ? 0.0f0 :
                 maximum(measure_word_width_cached(font, label, style.label_size_points) for label in x_labels)
        right = widest / 2.0f0
        left = max(left, widest / 2.0f0)
    end

    return (left, top, right, bottom, x_tick_count, y_tick_count)
end

function render_plot_content(view::PlotView, x_points::Float32, y_points::Float32, width_points::Float32, height_points::Float32, projection_matrix_points::Mat4{Float32})
    state = view.state
    style = view.style
    elements = view.elements

    # Calculate plot area (component bounds minus computed label insets)
    inset_left, inset_top, inset_right, inset_bottom, x_tick_count, y_tick_count = plot_layout(view, width_points, height_points)
    plot_x = x_points + inset_left
    plot_y = y_points + inset_top
    plot_width = width_points - inset_left - inset_right
    plot_height = height_points - inset_top - inset_bottom

    screen_bounds_points = Rectangle(x_points, y_points, width_points, height_points)


    if plot_width <= 0 || plot_height <= 0 || isempty(elements)
        return  # Not enough space or no data to draw
    end

    # Resolve the view bounds ONCE for the whole frame. `get_effective_bounds` falls through to
    # `calculate_bounds_from_elements` whenever the state has no explicit Rectangle — an auto-
    # scaled or partially-bounded plot — and that walks every point of every element. Calling it
    # from inside the per-point transform, as this function used to, made drawing a trace
    # quadratic in its length: a 4000-point sweep did 16 million bounds comparisons per frame.
    plot_area = Rectangle(plot_x, plot_y, plot_width, plot_height)
    effective_bounds = displayed_bounds(state, elements, plot_width, plot_height)
    transform = PlotTransform(effective_bounds, plot_area)

    # Transform data coordinates to screen coordinates. Retained for the element and axis
    # renderers that still walk points on the CPU; the polyline path applies `transform` in the
    # vertex shader instead and never calls this.
    function data_to_screen(data_x::Float32, data_y::Float32)::Tuple{Float32,Float32}
        return apply_transform(transform, data_x, data_y)
    end

    # Draw grid if enabled
    if style.show_grid
        x_ticks = generate_tick_positions(effective_bounds.x, effective_bounds.x + effective_bounds.width, x_tick_count; format=style.x_tick_format)
        y_ticks = generate_tick_positions(effective_bounds.y, effective_bounds.y + effective_bounds.height, y_tick_count; format=style.y_tick_format)

        # Between the ticks where the axis has an idea of it (a log axis's 2…9 of each decade), fainter.
        minor_x = minor_tick_positions(style.x_tick_format, effective_bounds.x, effective_bounds.x + effective_bounds.width, 8)
        minor_y = minor_tick_positions(style.y_tick_format, effective_bounds.y, effective_bounds.y + effective_bounds.height, 8)
        if !isempty(minor_x) || !isempty(minor_y)
            minor_color = Vec4{Float32}(style.grid_color[1], style.grid_color[2], style.grid_color[3], style.grid_color[4] * 0.4f0)
            draw_grid(effective_bounds, minor_x, minor_y, data_to_screen, minor_color, style.grid_width, DOT,
                projection_matrix_points; anti_aliasing_width=style.anti_aliasing_width)
        end

        draw_grid(
            effective_bounds,
            x_ticks,
            y_ticks,
            data_to_screen,
            style.grid_color,
            style.grid_width,
            DOT,  # DOT line style for grid
            projection_matrix_points;
            anti_aliasing_width=style.anti_aliasing_width
        )
    end

    # Draw axes and ticks if enabled
    if style.show_left_axis || style.show_right_axis || style.show_top_axis || style.show_bottom_axis || style.show_x_ticks || style.show_y_ticks
        x_ticks = generate_tick_positions(effective_bounds.x, effective_bounds.x + effective_bounds.width, x_tick_count; format=style.x_tick_format)
        y_ticks = generate_tick_positions(effective_bounds.y, effective_bounds.y + effective_bounds.height, y_tick_count; format=style.y_tick_format)

        draw_axes_with_labels(
            effective_bounds,
            x_ticks,
            y_ticks,
            data_to_screen,
            screen_bounds_points,
            style.axis_color,
            4.0f0,  # Axis line width
            projection_matrix_points;
            label_size_points=style.label_size_points,
            x_tick_significant_digits=style.x_tick_significant_digits,
            y_tick_significant_digits=style.y_tick_significant_digits,
            # The labels, not the formats: a keyword that could be any of four types is a call
            # dispatched at run time (`tick_label_strings`).
            x_tick_strings=tick_label_strings(x_ticks, style.x_tick_significant_digits, style.x_tick_format),
            y_tick_strings=tick_label_strings(y_ticks, style.y_tick_significant_digits, style.y_tick_format),
            label_color=style.axis_color,
            axis_color=style.axis_color,
            label_offset_px=TICK_LABEL_OFFSET_PX,
            tick_length_px=TICK_LENGTH_PX,
            anti_aliasing_width=style.anti_aliasing_width,
            show_left_axis=style.show_left_axis,
            show_right_axis=style.show_right_axis,
            show_top_axis=style.show_top_axis,
            show_bottom_axis=style.show_bottom_axis,
            show_x_tick_marks=style.show_x_tick_marks,
            show_y_tick_marks=style.show_y_tick_marks,
            show_x_tick_labels=style.show_x_tick_labels,
            show_y_tick_labels=style.show_y_tick_labels,
            x_label=style.x_label,
            y_label=style.y_label,
            show_x_label=style.show_x_label,
            show_y_label=style.show_y_label
        )
    end

    # Draw the plot elements, clipped to the drawing area by a scissor rectangle.
    #
    # The scissor replaces CPU clipping for anything that can be drawn straight from data space:
    # the polyline path uploads untransformed points and lets the GPU discard whatever lands
    # outside. Elements that still walk their points on the CPU keep their own culling, which is
    # now an optimisation (less geometry) rather than the thing that stops them drawing over the
    # axes.
    with_plot_area_scissor(plot_area, width_points, height_points) do
        for element in elements
            plot_element_muted(element) && continue
            as_plot_element(element) do element
                draw_plot_element_culled(element, data_to_screen, transform, projection_matrix_points, style, effective_bounds)
            end
        end
    end
end

"""
Run `f` with the GPU scissor clipped to `area`.

`area` is in the same point coordinates the plot draws in; `width_points`/`height_points` are
the component's full size in those coordinates. The scale from points to the pixels
`push_scissor!` wants is recovered from the active viewport rather than from `render_scale()`,
so this stays correct inside a render cache's framebuffer without threading its dimensions down
from `render_plot_to_framebuffer`.

The y axis flips on the way: plot points measure y from the top, GL measures it from the bottom
of the viewport.
"""
function with_plot_area_scissor(f::F, area::Rectangle, width_points::Float32, height_points::Float32) where {F}
    # The scale below is recovered from the viewport on the assumption that the viewport spans
    # exactly this component's point space — true when rendering into its own framebuffer, and
    # false on the vector path, which draws straight into the page. There the rectangle is
    # already in the right coordinates, so clip with it directly.
    vector_output(current_backend()) && return with_local_clip(f, area)

    viewport_x, viewport_y, viewport_width, viewport_height = GL_STATE.current_viewport

    scale_x = width_points > 0.0f0 ? Float32(viewport_width) / width_points : 1.0f0
    scale_y = height_points > 0.0f0 ? Float32(viewport_height) / height_points : 1.0f0

    left = Int32(viewport_x) + Int32(floor(area.x * scale_x))
    width = Int32(ceil(area.width * scale_x))
    height = Int32(ceil(area.height * scale_y))
    bottom = Int32(viewport_y) + Int32(viewport_height) - Int32(ceil((area.y + area.height) * scale_y))

    with_scissor_clip(f, left, bottom, max(Int32(0), width), max(Int32(0), height))
end

# Drawing functions for different plot element types with viewport culling
"""
Draw a line trace.

Every trace takes the GPU polyline path, patterned ones included: the points go to a cached
vertex buffer in *data* space and the vertex shader maps them to the screen, so redrawing after
a pan, a zoom or a resize costs a few uniforms and one instanced draw call — no transform, no
expansion, no upload. Clipping comes from the scissor rectangle the caller installed around the
plot area, which is why nothing is culled on the CPU here any more.
"""
function draw_plot_element_culled(element::LinePlotElement, data_to_screen::D, transform::PlotTransform, projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    if length(element.x_data) < 2 || length(element.y_data) < 2
        return
    end

    draw_polyline(
        current_backend(),
        element.x_data,
        element.y_data,
        transform,
        effective_bounds,
        element.color,
        element.hovered ? element.hover_width : element.width,
        element.line_style,
        element.line_cap,
        projection_matrix;
        anti_aliasing_width=style.anti_aliasing_width
    )
end

"""
Draw a scatter plot: one marker per sample.

Takes the GPU marker path — centres in data space, everything else a uniform, transform applied
in the vertex shader. The buffer is keyed on the point contents alone, so it is uploaded once and
reused across every pan and zoom.

The two-pass CPU cull this replaces (a 2% margin pass, then an exact one) made the geometry a
function of the view and so rebuilt it every frame. Clipping is the scissor's job now.
"""
function draw_plot_element_culled(element::ScatterPlotElement, data_to_screen::D, transform::PlotTransform, projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    if isempty(element.x_data) || isempty(element.y_data)
        return
    end

    points, key = marker_points_for(element.x_data, element.y_data)

    draw_markers_instanced(
        current_backend(),
        points,
        key,
        transform,
        element.fill_color,
        element.border_color,
        element.hovered ? element.hover_marker_size : element.marker_size,
        element.hovered ? element.hover_border_width : element.border_width,
        element.marker_type,
        projection_matrix;
        anti_aliasing_width=style.anti_aliasing_width
    )
end

"""
Draw a stem plot: a vertical line from the baseline to each sample, plus a marker at each tip.

The stems go through the GPU segment path. They are a bundle of independent 2-point lines, which
is the `DISJOINT_SEGMENTS` topology — one instance per stem, endpoints read straight from a
data-space buffer that is built once and reused across pans and zooms.

Two pieces of the old CPU pipeline are gone rather than ported. The baseline is no longer clamped
into the visible y range, and stems are no longer culled by x: both existed to keep geometry
inside the plot area before there was a scissor to do it, and both made the geometry a function
of the view, so every pan rebuilt it. The scissor now clips the honest geometry on the GPU.

Tip markers take the GPU marker path, which shares this buffer cache — see
`draw_markers_instanced`.
"""
function draw_plot_element_culled(element::StemPlotElement, data_to_screen::D, transform::PlotTransform, projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    if isempty(element.x_data) || isempty(element.y_data)
        return
    end

    stem_key = stem_segment_key(element.x_data, element.y_data, element.baseline)
    # Only build the points when the cache does not already hold this geometry — the steady state
    # is a hash over the data and nothing else.
    stem_points = polyline_buffer_resident(stem_key) ? Point2f[] :
                  stem_segments(element.x_data, element.y_data, element.baseline)

    draw_polyline_segments(
        current_backend(),
        stem_points,
        stem_key,
        transform,
        element.line_color,
        element.line_width,
        element.line_cap,
        projection_matrix;
        anti_aliasing_width=style.anti_aliasing_width
    )

    # Tip markers, from the same data-space buffer machinery as the stems. A NaN sample draws
    # neither a stem nor a marker: the stem builder skips it, and the marker shader collapses
    # its quad.
    marker_points, marker_key = marker_points_for(element.x_data, element.y_data)

    draw_markers_instanced(
        current_backend(),
        marker_points,
        marker_key,
        transform,
        element.fill_color,
        element.border_color,
        element.marker_size,
        element.border_width,
        element.marker_type,
        projection_matrix;
        anti_aliasing_width=style.anti_aliasing_width
    )
end

function draw_plot_element_culled(element::HeatmapElement, data_to_screen::D, transform::PlotTransform, projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    # Check if image overlaps with viewport
    x_min, x_max = element.x_range
    y_min, y_max = element.y_range

    # Simple bounds check - if image completely outside viewport, skip
    if x_max < effective_bounds.x || x_min > effective_bounds.x + effective_bounds.width ||
       y_max < effective_bounds.y || y_min > effective_bounds.y + effective_bounds.height
        return  # Image is completely outside viewport
    end

    # Draw the image plot with clipping bounds
    draw_image_plot_clipped(
        element,
        data_to_screen,
        projection_matrix,
        effective_bounds;
        anti_aliasing_width=style.anti_aliasing_width
    )
end

function draw_plot_element_culled(element::VerticalColorbar, data_to_screen::D, transform::PlotTransform, projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    # For vertical colorbar, use the full height and the value range
    min_val, max_val = element.value_range

    # Define the colorbar data coordinate bounds that will be mapped via data_to_screen
    # For vertical: thin width (0-1), height matches value range (min_val to max_val)
    colorbar_x_min = 0.0f0
    colorbar_x_max = 1.0f0
    colorbar_y_min = min_val
    colorbar_y_max = max_val

    # Draw the colorbar gradient using the proper data coordinate system
    draw_colorbar_gradient(element, :vertical,
        colorbar_x_min, colorbar_y_min, colorbar_x_max, colorbar_y_max,
        data_to_screen, projection_matrix, effective_bounds)
end

function draw_plot_element_culled(element::HorizontalColorbar, data_to_screen::D, transform::PlotTransform, projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    # For horizontal colorbar, use the full width and the value range
    min_val, max_val = element.value_range

    # Define the colorbar data coordinate bounds that will be mapped via data_to_screen
    # For horizontal: width matches value range (min_val to max_val), thin height (0-1)
    colorbar_x_min = min_val
    colorbar_x_max = max_val
    colorbar_y_min = 0.0f0
    colorbar_y_max = 1.0f0

    # Draw the colorbar gradient using the proper data coordinate system
    draw_colorbar_gradient(element, :horizontal,
        colorbar_x_min, colorbar_y_min, colorbar_x_max, colorbar_y_max,
        data_to_screen, projection_matrix, effective_bounds)
end

# --- Line hover detection helpers ---

function _point_to_segment_dist(px::Float32, py::Float32, ax::Float32, ay::Float32, bx::Float32, by::Float32)::Float32
    dx = bx - ax
    dy = by - ay
    len_sq = dx * dx + dy * dy
    if len_sq < 1.0f-10
        return sqrt((px - ax)^2 + (py - ay)^2)
    end
    t = clamp(((px - ax) * dx + (py - ay) * dy) / len_sq, 0.0f0, 1.0f0)
    return sqrt((px - (ax + t * dx))^2 + (py - (ay + t * dy))^2)
end

function _min_dist_to_line_screen(
    x_data::Vector{Float32}, y_data::Vector{Float32},
    px::Float32, py::Float32,
    to_screen_x::Function, to_screen_y::Function
)::Float32
    min_d = Inf32
    for i in 1:(length(x_data)-1)
        if isnan(x_data[i]) || isnan(y_data[i]) || isnan(x_data[i+1]) || isnan(y_data[i+1])
            continue
        end
        d = _point_to_segment_dist(
            px, py,
            to_screen_x(x_data[i]), to_screen_y(y_data[i]),
            to_screen_x(x_data[i+1]), to_screen_y(y_data[i+1])
        )
        min_d = min(min_d, d)
    end
    return min_d
end

function _detect_line_hover(view::PlotView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32)
    style = view.style
    # Must match the plot area used for rendering
    inset_left, inset_top, inset_right, inset_bottom = plot_area_insets(view, width, height)
    plot_x = x + inset_left
    plot_y = y + inset_top
    plot_width = width - inset_left - inset_right
    plot_height = height - inset_top - inset_bottom

    mouse_x = Float32(mouse_state.x)
    mouse_y = Float32(mouse_state.y)

    # Only update hover when mouse is within the plot area; otherwise let other
    # components (e.g. Legend) manage hover state without interference.
    if !(plot_width > 0 && plot_height > 0 &&
         mouse_x >= plot_x && mouse_x <= plot_x + plot_width &&
         mouse_y >= plot_y && mouse_y <= plot_y + plot_height)
        return
    end

    new_hover_idx::Union{Int,Nothing} = nothing

    effective_bounds = displayed_bounds(view.state, view.elements, plot_width, plot_height)
    if effective_bounds.width > 0 && effective_bounds.height > 0
        to_sx(dx) = plot_x + (dx - effective_bounds.x) / effective_bounds.width * plot_width
        to_sy(dy) = plot_y + (1.0f0 - (dy - effective_bounds.y) / effective_bounds.height) * plot_height

        hover_threshold = 8.0f0  # points
        best_dist = hover_threshold

        for (i, elem) in enumerate(view.elements)
            if elem isa LinePlotElement && !elem.muted && length(elem.x_data) >= 2
                d = _min_dist_to_line_screen(elem.x_data, elem.y_data, mouse_x, mouse_y, to_sx, to_sy)
                if d < best_dist
                    best_dist = d
                    new_hover_idx = i
                end
            elseif elem isa ScatterPlotElement && !elem.muted && length(elem.x_data) >= 1
                for j in 1:length(elem.x_data)
                    sx = to_sx(elem.x_data[j])
                    sy = to_sy(elem.y_data[j])
                    d = sqrt((mouse_x - sx)^2 + (mouse_y - sy)^2)
                    if d < best_dist
                        best_dist = d
                        new_hover_idx = i
                    end
                end
            end
        end
    end

    # Only fire callback when hover changes
    current_hover_idx = findfirst(e -> e.hovered, view.elements)
    if new_hover_idx !== current_hover_idx
        view.on_element_hover(new_hover_idx)
    end
end

function detect_click(view::PlotView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    # Get plot render cache using state's cache ID
    cache = get_render_cache(view.state.cache_id)
    z = Int32(parent_z + 1)

    # Hover detection over line traces (transparent — does not consume click)
    if view.on_element_hover !== nothing
        _detect_line_hover(view, mouse_state, x, y, width, height)
    end

    mouse_x = Float32(mouse_state.x) - x
    mouse_y = Float32(mouse_state.y) - y
    over_plot = hit_test(x, y, width, height, Float32(mouse_state.x), Float32(mouse_state.y))

    # A pinch zooms both axes about the cursor.
    if is_pinching(mouse_state) && over_plot
        factor = pinch_zoom_factor(mouse_state)
        return ClickResult(z, () -> handle_scroll_zoom(view, mouse_x, mouse_y, width, height, factor))
    end

    # Ctrl/Cmd + scroll zooms both axes, Shift + scroll the y-axis only, Alt + scroll the x-axis
    # only, all around the cursor. Plain scroll is left to whatever the plot sits in.
    if mouse_state.scroll_y != 0.0f0 && over_plot
        axis = is_command_key(mouse_state.modifier_keys) ? :both :
               mouse_state.modifier_keys.shift ? :y :
               mouse_state.modifier_keys.alt ? :x : nothing
        if axis !== nothing
            factor = scroll_zoom_factor(mouse_state)
            return ClickResult(z, () -> handle_scroll_zoom(view, mouse_x, mouse_y, width, height, factor, axis))
        end
    end

    # A trackpad swipe with no modifier pans, the plot following the fingers. Only a trackpad: a
    # wheel's plain scroll is left to whatever the plot sits in.
    if mouse_state.scroll_precise && over_plot && !has_any_modifier(mouse_state.modifier_keys) &&
       (mouse_state.scroll_x != 0.0f0 || mouse_state.scroll_y != 0.0f0)
        right = mouse_state.scroll_x * PRECISE_SCROLL_POINTS
        down = mouse_state.scroll_y * PRECISE_SCROLL_POINTS
        return ClickResult(z, () -> handle_scroll_pan(view, width, height, right, down))
    end

    # A double-click gives back the view the plot was given, undoing every zoom and pan.
    if mouse_state.was_double_clicked[LeftButton] && view.state.current_bounds !== nothing &&
       inside_component(view, x, y, width, height, Float32(mouse_state.x), Float32(mouse_state.y))
        return ClickResult(z, () -> view.on_state_change(reset_plot_view_bounds(view.state)))
    end

    # Check for middle mouse button drag (pan functionality)
    if mouse_state.is_dragging[MiddleButton]
        if mouse_state.drag_start_position[MiddleButton] !== nothing
            # Check if drag started inside plot bounds
            drag_start = mouse_state.drag_start_position[MiddleButton]
            drag_start_x = Float32(drag_start[1]) - x
            drag_start_y = Float32(drag_start[2]) - y

            if drag_start_x >= 0 && drag_start_x <= width && drag_start_y >= 0 && drag_start_y <= height
                pan_action() = handle_middle_button_drag(view, mouse_state, x, y, width, height)
                return ClickResult(z, () -> pan_action())
            end
        end
    elseif view.state.drag_cursor_position !== nothing
        # Reset drag cursor position when middle button is released
        new_state = PlotState(view.state; drag_cursor_position=nothing, is_dragging=false)
        view.on_state_change(new_state)
    end

    return nothing
end

"""
Scale the plot's span by `zoom_factor` (below 1 zooms in) about the cursor, along `axis` (`:x`,
`:y` or `:both`). The factor is a zoom gesture's (`scroll_zoom_factor`, `pinch_zoom_factor`).
"""
function handle_scroll_zoom(view::PlotView, mouse_x::Float32, mouse_y::Float32, plot_width::Float32, plot_height::Float32, zoom_factor::Float32, axis::Symbol=:both)

    # Get current plot bounds or use auto-calculated bounds
    current_state = view.state

    # Get current effective bounds
    effective_bounds = if !isnothing(current_state.current_bounds)
        current_state.current_bounds
    else
        displayed_bounds(current_state, view.elements, plot_width, plot_height)
    end

    min_x = effective_bounds.x
    max_x = effective_bounds.x + effective_bounds.width
    min_y = effective_bounds.y
    max_y = effective_bounds.y + effective_bounds.height

    # Convert mouse position to data coordinates
    x_range = max_x - min_x
    y_range = max_y - min_y

    mouse_data_x = min_x + (mouse_x / plot_width) * x_range
    mouse_data_y = max_y - (mouse_y / plot_height) * y_range  # Flip Y coordinate

    # Calculate new bounds centered around mouse position
    new_x_range = x_range * zoom_factor
    new_y_range = y_range * zoom_factor

    # Zoom around the cursor, constrained to the requested axis (:x, :y, or :both)
    zoom_x = axis !== :y
    zoom_y = axis !== :x
    new_min_x = zoom_x ? mouse_data_x - (mouse_data_x - min_x) * zoom_factor : min_x
    new_max_x = zoom_x ? mouse_data_x + (max_x - mouse_data_x) * zoom_factor : max_x
    new_min_y = zoom_y ? mouse_data_y - (mouse_data_y - min_y) * zoom_factor : min_y
    new_max_y = zoom_y ? mouse_data_y + (max_y - mouse_data_y) * zoom_factor : max_y

    # Create new current bounds
    new_current_bounds = Rectangle(new_min_x, new_min_y, new_max_x - new_min_x, new_max_y - new_min_y)

    new_state = PlotState(current_state;
        current_bounds=new_current_bounds,
        auto_scale=false  # Disable auto_scale when user zooms
    )

    # Notify callback for state management - user must handle updating the PlotView
    view.on_state_change(new_state)
end

"""
Move the plot's content `right` points to the right and `down` points down the screen, as a
trackpad swipe does (its deltas already carry the system's scroll direction).
"""
function handle_scroll_pan(view::PlotView, plot_width::Float32, plot_height::Float32, right::Float32, down::Float32)
    bounds = view.state.current_bounds !== nothing ? view.state.current_bounds :
             displayed_bounds(view.state, view.elements, plot_width, plot_height)
    # Data y grows upward: content moving down the screen is the view moving up the data.
    new_bounds = Rectangle(bounds.x - right * bounds.width / plot_width,
        bounds.y + down * bounds.height / plot_height, bounds.width, bounds.height)
    view.on_state_change(PlotState(view.state; current_bounds=new_bounds, auto_scale=false))
end

function handle_middle_button_drag(view::PlotView, mouse_state::InputState, plot_x::Float32, plot_y::Float32, plot_width::Float32, plot_height::Float32)
    # Get current plot state
    current_state = view.state

    # Calculate drag movement using InputState
    if isnothing(mouse_state.last_drag_position[MiddleButton])
        return  # No valid drag positions
    end

    # Get current effective bounds
    effective_bounds = if !isnothing(current_state.current_bounds)
        current_state.current_bounds
    else
        displayed_bounds(current_state, view.elements, plot_width, plot_height)
    end

    # Get current mouse position relative to plot
    current_x_screen = Float32(mouse_state.x) - plot_x
    current_y_screen = Float32(mouse_state.y) - plot_y

    # Convert current mouse position to plot coordinates
    x_range = effective_bounds.width
    y_range = effective_bounds.height

    current_mouse_plot = (
        effective_bounds.x + (current_x_screen / plot_width) * x_range,
        effective_bounds.y + effective_bounds.height - (current_y_screen / plot_height) * y_range
    )

    if mouse_state.is_dragging[MiddleButton] && !current_state.is_dragging
        # Drag just started - store the plot coordinate
        new_state = PlotState(current_state;
            is_dragging=true,
            drag_cursor_position=current_mouse_plot
        )
        view.on_state_change(new_state)
        return
    end

    # Handle ongoing drag - adjust bounds so mouse stays at same plot coordinate
    if mouse_state.is_dragging[MiddleButton] && current_state.is_dragging && !isnothing(current_state.drag_cursor_position)
        # Calculate how much to shift the view so the drag start position stays under the cursor
        offset_x = current_state.drag_cursor_position[1] - current_mouse_plot[1]
        offset_y = current_state.drag_cursor_position[2] - current_mouse_plot[2]

        # Apply offset to bounds
        new_min_x = effective_bounds.x + offset_x
        new_min_y = effective_bounds.y + offset_y

        # Create new current bounds
        new_current_bounds = Rectangle(new_min_x, new_min_y, x_range, y_range)

        # Create new state with updated pan bounds
        new_state = PlotState(current_state;
            current_bounds=new_current_bounds,
            auto_scale=false  # Disable auto_scale during drag
        )

        # Update the plot state
        view.on_state_change(new_state)
    end
end

"""
Draw a colorbar gradient using the existing heatmap drawing system with proper coordinate transform.
"""
function draw_colorbar_gradient(
    element::Union{VerticalColorbar,HorizontalColorbar},
    orientation::Symbol,
    data_x_min::Float32, data_y_min::Float32,
    data_x_max::Float32, data_y_max::Float32,
    data_to_screen::D,
    projection_matrix::Mat4{Float32},
    effective_bounds::Rectangle
) where {D}
    # Create gradient data that maps to the coordinate range
    if orientation == :vertical
        # For vertical colorbar: create thin tall matrix (2 columns, gradient_pixels rows)
        cols, rows = 2, element.gradient_pixels
        # Create gradient from bottom (data_y_min) to top (data_y_max)
        gradient_data = Float32[data_y_min + (j - 1) / (rows - 1) * (data_y_max - data_y_min) for i in 1:cols, j in 1:rows]
    else
        # For horizontal colorbar: create thin wide matrix (gradient_pixels columns, 2 rows)
        cols, rows = element.gradient_pixels, 2
        # Create gradient from left (data_x_min) to right (data_x_max)
        gradient_data = Float32[data_x_min + (i - 1) / (cols - 1) * (data_x_max - data_x_min) for i in 1:cols, j in 1:rows]
    end

    # Create a temporary HeatmapElement with the proper coordinate ranges
    temp_heatmap = HeatmapElement(
        gradient_data;
        x_range=(data_x_min, data_x_max),
        y_range=(data_y_min, data_y_max),
        colormap=element.colormap,
        nan_color=(1.0f0, 0.0f0, 1.0f0, 1.0f0),
        background_color=(0.0f0, 0.0f0, 0.0f0, 1.0f0),
        value_range=element.value_range  # Use the actual value range for color mapping
    )

    # Use the existing heatmap drawing function with the provided data_to_screen transform
    draw_image_plot_clipped(
        temp_heatmap,
        data_to_screen,  # Use the provided coordinate transform
        projection_matrix,
        effective_bounds;
        anti_aliasing_width=1.0f0
    )
end