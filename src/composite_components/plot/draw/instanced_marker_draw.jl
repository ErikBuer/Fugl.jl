"""
    marker_point_key(x_data, y_data) -> UInt

Buffer-cache key for a marker set. Content-derived and view-independent — markers are not
culled or decimated, so nothing about the current view enters the geometry.
"""
function marker_point_key(x_data::Vector{Float32}, y_data::Vector{Float32})::UInt
    return hash((polyline_data_hash(x_data, y_data), :markers))
end

draw_markers_instanced(::RenderBackend, args...; kwargs...) = nothing

"""
Headless variant: build the point set so the compile workload covers it, then stop.
"""
function draw_markers_instanced(::NullBackend, points::Vector{Point2f}, ::UInt, ::PlotTransform,
    ::Vec4{Float32}, ::Vec4{Float32}, ::Float32, ::Float32, ::MarkerType, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)
    return nothing
end

"""
    draw_markers_instanced(::GLBackend, points, key, transform, fill, border, size, border_width,
                           marker_type, projection)

Draw one marker per point, from data-space centres, with the transform applied in the vertex
shader.

Everything that is constant across the element — fill, border, size, border width, shape — is a
uniform, so the only per-marker data on the GPU is a `vec2` centre. That buffer is content-keyed
and view-independent: it is uploaded the first time this point set is seen and then survives
every pan, zoom and resize.

Markers are not culled here. The old path dropped any marker whose centre fell outside the axes,
which made the geometry depend on the view and so rebuilt it every frame; it also made a marker
sitting on the boundary vanish entirely rather than be drawn clipped. The plot area is scissored
now, so the GPU clips them — a marker straddling the edge shows the half that is inside, which is
what the line through it already does.
"""
function draw_markers_instanced(::GLBackend, points::Vector{Point2f}, key::UInt,
    transform::PlotTransform, fill_color::Vec4{Float32}, border_color::Vec4{Float32},
    marker_size::Float32, border_width::Float32, marker_type::MarkerType,
    projection_matrix::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)

    resident = get(_polyline_buffers, key, nothing)
    buffer = if resident !== nothing
        resident.last_access_frame = _render_cache_frame[]
        resident
    else
        polyline_buffer!(key, points; topology=POINT_MARKERS)
    end
    buffer === nothing && return nothing

    instance_count = polyline_instance_count(buffer)
    instance_count < 1 && return nothing

    program = instanced_marker_prog[]
    GL.bind(program)
    GL.gluniform(program, :projection, projection_matrix)
    GL.gluniform(program, :data_scale, transform.scale)
    GL.gluniform(program, :data_offset, transform.offset)
    GL.gluniform(program, :fill_color, fill_color)
    GL.gluniform(program, :border_color, border_color)
    GL.gluniform(program, :marker_size, marker_size)
    GL.gluniform(program, :border_width, border_width)
    GL.gluniform(program, :marker_type, Float32(marker_type))
    GL.gluniform(program, :anti_aliasing_width, resolve_anti_aliasing_width(anti_aliasing_width))

    # The VAO belongs to the buffer cache and outlives this draw — not a `retire!` candidate.
    ModernGL.glBindVertexArray(buffer.vao)
    GL.flush_pending_before_draw!()
    GL.count_draw!()
    ModernGL.glDrawArraysInstanced(ModernGL.GL_TRIANGLES, 0, 6, instance_count)
    ModernGL.glBindVertexArray(0)

    return nothing
end

"""
    marker_points_for(x_data, y_data) -> (points, key)

Point set and cache key for a marker element. `points` comes back empty when the buffer is
already resident, which is the steady state — the caller pays only the content hash.
"""
function marker_points_for(x_data::Vector{Float32}, y_data::Vector{Float32})
    key = marker_point_key(x_data, y_data)
    polyline_buffer_resident(key) && return (Point2f[], key)
    return (interleave_points(x_data, y_data), key)
end
