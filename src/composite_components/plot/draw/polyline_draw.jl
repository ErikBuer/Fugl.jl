include("polyline_buffer.jl")
include("polyline_decimate.jl")

"""
The data -> screen mapping for a plot's drawing area, as an affine map plus the pixel rectangle
it lands in.

`draw_line_plot` and friends take a `data_to_screen::Function` closure and call it once per
point, through an untyped field, allocating a tuple each time. The same mapping expressed as
four numbers can be handed to the GPU as two uniforms and applied to every point for free — and
changing the view then means rewriting two uniforms instead of re-transforming and re-uploading
every point.

`screen = data * scale + offset`, in points (not pixels); `scale[2]` is negative because data y
grows upward while screen y grows downward.
"""
struct PlotTransform
    scale::Point2f
    offset::Point2f
    area::Rectangle   # the plot's drawing area in points, for clipping and pixel budgeting
end

"""
Build the transform mapping `bounds` (data space) onto `area` (screen points).
"""
function PlotTransform(bounds::Rectangle, area::Rectangle)
    # A degenerate range would divide by zero; the plot draws nothing useful either way, so map
    # everything to the area origin rather than emitting Infs into a vertex buffer.
    scale_x = bounds.width > 0.0f0 ? area.width / bounds.width : 0.0f0
    scale_y = bounds.height > 0.0f0 ? -area.height / bounds.height : 0.0f0
    offset_x = area.x - bounds.x * scale_x
    offset_y = area.y + area.height - bounds.y * scale_y
    return PlotTransform(Point2f(scale_x, scale_y), Point2f(offset_x, offset_y), area)
end

"""
Apply the transform on the CPU. Only for callers that need a single point (hit-testing, hover);
the draw path leaves this to the vertex shader.
"""
@inline function apply_transform(transform::PlotTransform, x::Float32, y::Float32)::Tuple{Float32,Float32}
    return (x * transform.scale[1] + transform.offset[1], y * transform.scale[2] + transform.offset[2])
end

"""
Whether a trace's points need cumulative screen-space arc length shipped alongside them.

Only patterned lines do — dash phase is measured in pixels along the line. A solid line's buffer
stays at two floats per point and, more importantly, stays keyed on its contents alone, so it is
uploaded once and survives every pan *and* zoom. A patterned line's buffer has to be rebuilt
whenever the scale changes; see [`polyline_progress_interleaved`](@ref).
"""
@inline function polyline_needs_progress(line_style::LinePattern)::Bool
    return line_style != SOLID
end

"""
    polyline_points_for(element, transform) -> (points, key)

The point set to draw for `element` under `transform`, and the cache key identifying it.

Returns the trace verbatim when it is not dense enough to be worth reducing, and a min/max
decimation of it when it is — see [`decimate_minmax`](@ref). The decimated key folds in the
visible x-range and the column count, because those change what the reduction produces; the
exact key does not, because they do not.

`nothing` for `points` means "already resident under this key" — the caller can bind and draw
without building anything, which is the steady-state path.
"""
function polyline_points_for(x_data::Vector{Float32}, y_data::Vector{Float32},
    transform::PlotTransform, bounds::Rectangle, line_style::LinePattern)

    data_hash = polyline_data_hash(x_data, y_data)
    needs_progress = polyline_needs_progress(line_style)

    columns = max(1, round(Int, transform.area.width))
    dense = length(x_data) > POLYLINE_DECIMATION_THRESHOLD[] * columns
    decimate = dense && x_is_non_decreasing(x_data)

    # The scale enters the key only for patterned lines, whose arc lengths depend on it. A solid
    # line must not be keyed on the view, or every zoom frame would rebuild every trace.
    scale_key = needs_progress ? (transform.scale[1], transform.scale[2]) : (0.0f0, 0.0f0)

    key = if decimate
        hash((data_hash, :minmax, columns, bounds.x, bounds.x + bounds.width, line_style, scale_key))
    else
        hash((data_hash, :exact, line_style, scale_key))
    end

    polyline_buffer_resident(key) && return (nothing, key)

    points = if decimate
        decimate_minmax(x_data, y_data, bounds.x, bounds.x + bounds.width, columns)
    else
        interleave_points(x_data, y_data)
    end

    needs_progress && return (polyline_progress_interleaved(points, transform.scale), key)
    return (points, key)
end

draw_polyline(::RenderBackend, args...; kwargs...) = nothing

"""
Headless variant: run the CPU half (hashing, decimation, interleaving) so the compile workload
covers it, then stop before any GL call. Mirrors how the batched path handles `NullBackend`.
"""
function draw_polyline(::NullBackend, x_data::Vector{Float32}, y_data::Vector{Float32},
    transform::PlotTransform, bounds::Rectangle, ::Vec4{Float32}, ::Float32,
    line_style::LinePattern, ::LineCap, ::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)
    length(x_data) >= 2 && polyline_points_for(x_data, y_data, transform, bounds, line_style)
    return nothing
end

"""
    draw_polyline(::GLBackend, x_data, y_data, transform, bounds, color, width, cap, projection)

Draw one trace from its data-space points, with the data -> screen mapping applied in the vertex
shader.

The steady-state cost is a content hash over the points, a VAO bind, a handful of uniforms and
one `glDrawArraysInstanced`. Nothing is transformed, expanded, or uploaded — the points went to
the GPU the first time this trace was seen and stay there (see `polyline_buffer.jl`).

A patterned line additionally carries cumulative screen-space arc length per point, so its
buffer is rebuilt when the view's *scale* changes (a zoom) but not when it merely translates (a
pan). See [`polyline_progress_interleaved`](@ref).

Clipping is the caller's job, via a scissor rectangle around the plot area: this path uploads
data-space points untouched, so anything outside the view is drawn and then discarded by the
scissor test rather than being clipped away on the CPU first.
"""
function draw_polyline(::GLBackend, x_data::Vector{Float32}, y_data::Vector{Float32},
    transform::PlotTransform, bounds::Rectangle, color::Vec4{Float32}, width::Float32,
    line_style::LinePattern, line_cap::LineCap, projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)

    (length(x_data) < 2 || length(x_data) != length(y_data)) && return nothing

    points, key = polyline_points_for(x_data, y_data, transform, bounds, line_style)

    buffer = if points === nothing
        resident = _polyline_buffers[key]
        resident.last_access_frame = _render_cache_frame[]
        resident
    else
        # A patterned line arrives already interleaved as (x, y, arc_length) triples.
        polyline_needs_progress(line_style) ?
        polyline_buffer!(key, points::Vector{Float32}, length(points) ÷ 3) :
        polyline_buffer!(key, points::Vector{Point2f})
    end
    buffer === nothing && return nothing

    instance_count = polyline_instance_count(buffer)
    instance_count < 1 && return nothing

    program = polyline_prog[]
    GL.bind(program)
    GL.gluniform(program, :projection, projection_matrix)
    GL.gluniform(program, :data_scale, transform.scale)
    GL.gluniform(program, :data_offset, transform.offset)
    GL.gluniform(program, :line_color, color)
    GL.gluniform(program, :line_width, width)
    GL.gluniform(program, :progress_scale, 1.0f0)
    GL.gluniform(program, :line_cap_type, Float32(line_cap))
    GL.gluniform(program, :line_pattern, Float32(line_style))
    GL.gluniform(program, :anti_aliasing_width, resolve_anti_aliasing_width(anti_aliasing_width))

    # The VAO belongs to the cache and outlives this draw, so it must not go through `retire!`.
    ModernGL.glBindVertexArray(buffer.vao)
    GL.flush_pending_before_draw!()
    GL.count_draw!()
    ModernGL.glDrawArraysInstanced(ModernGL.GL_TRIANGLES, 0, 6, instance_count)
    ModernGL.glBindVertexArray(0)

    return nothing
end

draw_polyline_segments(::RenderBackend, args...; kwargs...) = nothing

"""
Headless variant: build the segment geometry so the compile workload covers it, then stop.
"""
function draw_polyline_segments(::NullBackend, points::Vector{Point2f}, ::UInt, ::PlotTransform,
    ::Vec4{Float32}, ::Float32, ::LineCap, ::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)
    return nothing
end

"""
    draw_polyline_segments(::GLBackend, points, key, transform, color, width, cap, projection)

Draw a bundle of independent 2-point segments — stem plots, error bars — from data-space points.

Same machinery as [`draw_polyline`](@ref), differing only in topology: `points` holds each
segment's two endpoints back to back rather than a shared chain, so instance `i` reads points
`2i-1` and `2i`. `key` identifies the geometry for the buffer cache and must be derived from
whatever the points were built from.

Always solid: a stem is a single short segment, so a dash pattern along it would be meaningless.
"""
function draw_polyline_segments(::GLBackend, points::Vector{Point2f}, key::UInt,
    transform::PlotTransform, color::Vec4{Float32}, width::Float32, line_cap::LineCap,
    projection_matrix::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)

    resident = get(_polyline_buffers, key, nothing)
    buffer = if resident !== nothing
        resident.last_access_frame = _render_cache_frame[]
        resident
    else
        polyline_buffer!(key, points; topology=DISJOINT_SEGMENTS)
    end
    buffer === nothing && return nothing

    instance_count = polyline_instance_count(buffer)
    instance_count < 1 && return nothing

    program = polyline_prog[]
    GL.bind(program)
    GL.gluniform(program, :projection, projection_matrix)
    GL.gluniform(program, :data_scale, transform.scale)
    GL.gluniform(program, :data_offset, transform.offset)
    GL.gluniform(program, :line_color, color)
    GL.gluniform(program, :line_width, width)
    GL.gluniform(program, :progress_scale, 1.0f0)
    GL.gluniform(program, :line_cap_type, Float32(line_cap))
    GL.gluniform(program, :line_pattern, Float32(SOLID))
    GL.gluniform(program, :anti_aliasing_width, resolve_anti_aliasing_width(anti_aliasing_width))

    ModernGL.glBindVertexArray(buffer.vao)
    GL.flush_pending_before_draw!()
    GL.count_draw!()
    ModernGL.glDrawArraysInstanced(ModernGL.GL_TRIANGLES, 0, 6, instance_count)
    ModernGL.glBindVertexArray(0)

    return nothing
end

"""
    stem_segment_key(x_data, y_data, baseline) -> UInt

Buffer-cache key for a stem plot's geometry. Content-derived and view-independent, matching
[`stem_segments`](@ref).
"""
function stem_segment_key(x_data::Vector{Float32}, y_data::Vector{Float32}, baseline::Float32)::UInt
    return hash((polyline_data_hash(x_data, y_data), :stems, baseline))
end

"""
    cached_polyline_key(key, line_style) -> UInt

The buffer key `draw_cached_polyline` stores `key`'s geometry under. A patterned line's buffer
carries arc lengths and a solid one does not, so the two cannot share an entry.
"""
@inline function cached_polyline_key(key::UInt, line_style::LinePattern)::UInt
    return hash((key, :cached_polyline, polyline_needs_progress(line_style)))
end

"""
    cached_polyline_upload(points, line_style)

What `draw_cached_polyline` uploads for `points`: the points themselves for a solid line, and for
a patterned one `(x, y, arc_length)` triples with the arc length in *data* units, for the shader
to scale by `progress_scale`.
"""
function cached_polyline_upload(points::Vector{Point2f}, line_style::LinePattern)
    polyline_needs_progress(line_style) || return points
    return polyline_progress_interleaved(points, Point2f(1.0f0, 1.0f0))
end

draw_cached_polyline(::RenderBackend, args...; kwargs...) = nothing

"""
Headless variant: build and pack the points, so the compile workload covers the CPU half, and stop
before any GL call.
"""
function draw_cached_polyline(::NullBackend, key::UInt, build_points::Function,
    transform::PlotTransform, ::Vec4{Float32}, ::Float32, line_style::LinePattern, ::LineCap,
    ::Mat4{Float32}; progress_scale::Float32=1.0f0, anti_aliasing_width::Float32=1.5f0)
    cached_polyline_upload(build_points()::Vector{Point2f}, line_style)
    return nothing
end

"""
    draw_cached_polyline(::GLBackend, key, build_points, transform, color, width, line_style,
                         line_cap, projection; progress_scale=1, anti_aliasing_width=1.5)

Draw a polyline whose points stay on the GPU under a key the caller chooses, calling
`build_points()` — which returns the data-space points as a `Vector{Point2f}` — only when that key
is not resident.

[`draw_polyline`](@ref) keys a trace by hashing its points, which it has to have in hand. A caller
that can name its geometry more cheaply — by the few values it is built from, say a curve's
control points rather than the hundreds of points flattening it yields — passes that name as `key`
and never builds the points again while they are resident. `key` must change whenever the points
would; nothing checks.

A patterned line's arc lengths are stored in data units and turned into screen units in the
shader by `progress_scale`, so its buffer survives a zoom as well as a pan. That is only right
for an isotropic transform, where `progress_scale` is the one scale both axes share; a plot,
whose axes scale independently, uses `draw_polyline` instead.
"""
function draw_cached_polyline(::GLBackend, key::UInt, build_points::Function,
    transform::PlotTransform, color::Vec4{Float32}, width::Float32, line_style::LinePattern,
    line_cap::LineCap, projection_matrix::Mat4{Float32};
    progress_scale::Float32=1.0f0, anti_aliasing_width::Float32=1.5f0)

    buffer_key = cached_polyline_key(key, line_style)
    resident = get(_polyline_buffers, buffer_key, nothing)
    buffer = if resident !== nothing
        resident.last_access_frame = _render_cache_frame[]
        resident
    else
        points = build_points()::Vector{Point2f}
        length(points) < 2 && return nothing
        upload = cached_polyline_upload(points, line_style)
        upload isa Vector{Float32} ?
        polyline_buffer!(buffer_key, upload, length(points)) :
        polyline_buffer!(buffer_key, upload)
    end
    buffer === nothing && return nothing

    instance_count = polyline_instance_count(buffer)
    instance_count < 1 && return nothing

    program = polyline_prog[]
    GL.bind(program)
    GL.gluniform(program, :projection, projection_matrix)
    GL.gluniform(program, :data_scale, transform.scale)
    GL.gluniform(program, :data_offset, transform.offset)
    GL.gluniform(program, :line_color, color)
    GL.gluniform(program, :line_width, width)
    GL.gluniform(program, :progress_scale, progress_scale)
    GL.gluniform(program, :line_cap_type, Float32(line_cap))
    GL.gluniform(program, :line_pattern, Float32(line_style))
    GL.gluniform(program, :anti_aliasing_width, resolve_anti_aliasing_width(anti_aliasing_width))

    ModernGL.glBindVertexArray(buffer.vao)
    GL.flush_pending_before_draw!()
    GL.count_draw!()
    ModernGL.glDrawArraysInstanced(ModernGL.GL_TRIANGLES, 0, 6, instance_count)
    ModernGL.glBindVertexArray(0)

    return nothing
end
