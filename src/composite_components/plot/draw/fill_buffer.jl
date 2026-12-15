"""
Handle for one polygon's triangles as they live on the GPU: a VAO over a vertex buffer of
data-space points and an index buffer of triangles.
"""
mutable struct FillBuffer
    vao::UInt32
    vbo::UInt32
    ebo::UInt32
    index_count::Int32
    capacity_bytes::Int
    last_access_frame::Int64
end

const _fill_buffers = Dict{UInt,FillBuffer}()

"""
Upload `vertices` and `triangles` (zero-based indices) under `key`.
"""
function upload_fill_buffer!(key::UInt, vertices::Vector{Point2f},
    triangles::Vector{NgonFace{3,UInt32}})::Union{FillBuffer,Nothing}
    gl_active() || return nothing
    (length(vertices) < 3 || isempty(triangles)) && return nothing

    vao_ref = Ref{UInt32}(0)
    ModernGL.glGenVertexArrays(1, vao_ref)
    vbo_ref = Ref{UInt32}(0)
    ModernGL.glGenBuffers(1, vbo_ref)
    ebo_ref = Ref{UInt32}(0)
    ModernGL.glGenBuffers(1, ebo_ref)

    ModernGL.glBindVertexArray(vao_ref[])
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, vbo_ref[])
    GC.@preserve vertices ModernGL.glBufferData(
        ModernGL.GL_ARRAY_BUFFER, sizeof(vertices), pointer(vertices), ModernGL.GL_STATIC_DRAW)
    ModernGL.glEnableVertexAttribArray(0)
    ModernGL.glVertexAttribPointer(0, 2, ModernGL.GL_FLOAT, ModernGL.GL_FALSE, Int32(sizeof(Point2f)), C_NULL)
    # The element buffer binding is VAO state, so it is bound while the VAO is.
    ModernGL.glBindBuffer(ModernGL.GL_ELEMENT_ARRAY_BUFFER, ebo_ref[])
    GC.@preserve triangles ModernGL.glBufferData(
        ModernGL.GL_ELEMENT_ARRAY_BUFFER, sizeof(triangles), pointer(triangles), ModernGL.GL_STATIC_DRAW)
    ModernGL.glBindVertexArray(0)
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, 0)
    ModernGL.glBindBuffer(ModernGL.GL_ELEMENT_ARRAY_BUFFER, 0)

    buffer = FillBuffer(vao_ref[], vbo_ref[], ebo_ref[], Int32(3 * length(triangles)),
        sizeof(vertices) + sizeof(triangles), _render_cache_frame[])
    _fill_buffers[key] = buffer
    return buffer
end

"""
Delete one fill buffer's GL objects and drop it from the cache.
"""
function free_fill_buffer!(key::UInt)
    buffer = get(_fill_buffers, key, nothing)
    buffer === nothing && return nothing
    delete!(_fill_buffers, key)
    if gl_active()
        buffer.vao != 0 && ModernGL.glDeleteVertexArrays(1, Ref(buffer.vao))
        buffer.vbo != 0 && ModernGL.glDeleteBuffers(1, Ref(buffer.vbo))
        buffer.ebo != 0 && ModernGL.glDeleteBuffers(1, Ref(buffer.ebo))
    end
    buffer.vao = 0
    buffer.vbo = 0
    buffer.ebo = 0
    return nothing
end

"""
Drop every fill buffer. Part of `clear_polyline_buffers!`.
"""
function clear_fill_buffers!()
    for key in collect(keys(_fill_buffers))
        free_fill_buffer!(key)
    end
    empty!(_fill_buffers)
    return nothing
end

"""
Free fill buffers drawn from neither recently nor within the budget — the same two passes, and
the same limits, as `evict_unused_polyline_buffers!`, which calls this. Returns the number freed.
"""
function evict_unused_fill_buffers!()::Int
    gl_active() || return 0
    isempty(_fill_buffers) && return 0

    frame = _render_cache_frame[]
    protected_after = frame - RENDER_CACHE_EVICTION_GRACE_FRAMES
    freed = 0

    max_idle = POLYLINE_BUFFER_MAX_IDLE_FRAMES[]
    for key in collect(keys(_fill_buffers))
        buffer = _fill_buffers[key]
        buffer.last_access_frame > protected_after && continue
        if frame - buffer.last_access_frame > max_idle
            free_fill_buffer!(key)
            freed += 1
        end
    end

    budget = POLYLINE_BUFFER_BUDGET_BYTES[]
    total = sum(buffer.capacity_bytes for buffer in values(_fill_buffers); init=0)
    if total > budget
        candidates = [(buffer.last_access_frame, key) for (key, buffer) in _fill_buffers
                                                          if buffer.last_access_frame <= protected_after]
        sort!(candidates; by=first)
        for (_, key) in candidates
            total <= budget && break
            total -= _fill_buffers[key].capacity_bytes
            free_fill_buffer!(key)
            freed += 1
        end
    end
    return freed
end

draw_cached_fill(::RenderBackend, args...; kwargs...) = nothing

"""
Headless variant: build the triangles, so the compile workload covers the CPU half, and stop.
"""
function draw_cached_fill(::NullBackend, key::UInt, build_triangles::Function,
    ::PlotTransform, ::Vec4{Float32}, ::Mat4{Float32})
    build_triangles()
    return nothing
end

"""
    draw_cached_fill(::GLBackend, key, build_triangles, transform, color, projection)

Fill a polygon whose triangles stay on the GPU under `key`, calling `build_triangles()` only when
that key is not resident. It returns `(vertices, triangles)` — data-space points and zero-based
triangles — or `nothing` for a polygon with nothing to fill. `key` must change whenever the
triangles would; nothing checks. The polyline counterpart is [`draw_cached_polyline`](@ref).
"""
function draw_cached_fill(::GLBackend, key::UInt, build_triangles::Function,
    transform::PlotTransform, color::Vec4{Float32}, projection_matrix::Mat4{Float32})

    resident = get(_fill_buffers, key, nothing)
    buffer = if resident !== nothing
        resident.last_access_frame = _render_cache_frame[]
        resident
    else
        geometry = build_triangles()
        geometry === nothing && return nothing
        vertices, triangles = geometry
        upload_fill_buffer!(key, vertices, triangles)
    end
    buffer === nothing && return nothing

    program = cached_fill_prog[]
    GL.bind(program)
    GL.gluniform(program, :projection, projection_matrix)
    GL.gluniform(program, :data_scale, transform.scale)
    GL.gluniform(program, :data_offset, transform.offset)
    GL.gluniform(program, :fill_color, color)

    ModernGL.glBindVertexArray(buffer.vao)
    GL.flush_pending_before_draw!()
    GL.count_draw!()
    ModernGL.glDrawElements(ModernGL.GL_TRIANGLES, buffer.index_count, ModernGL.GL_UNSIGNED_INT, C_NULL)
    ModernGL.glBindVertexArray(0)
    return nothing
end
