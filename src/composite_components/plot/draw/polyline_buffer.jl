"""
How consecutive points in a buffer group into drawn segments.

`CONNECTED_POLYLINE` is a trace: instance `i` spans points `i` and `i+1`, so N points give N-1
segments sharing endpoints. `DISJOINT_SEGMENTS` is a bundle of independent 2-point lines — stem
plots, error bars, whiskers: instance `i` spans points `2i-1` and `2i`, and consecutive segments
are unrelated. `POINT_MARKERS` is one instance per point, reading only the first endpoint —
scatter markers and stem tips.

The differences at draw time are how far the per-instance attributes advance and how many
instances there are, nothing else, so all three share one buffer layout and one cache. Markers
bind a different *program* to that same VAO, which is fine: attribute arrays are bound by
location, and a location the bound program does not declare is simply not read.
"""
@enum PolylineTopology CONNECTED_POLYLINE DISJOINT_SEGMENTS POINT_MARKERS

"""
Points the per-instance attributes advance between instances.
"""
@inline function polyline_point_stride(topology::PolylineTopology)::Int
    return topology == DISJOINT_SEGMENTS ? 2 : 1
end

"""
Handle for one trace's points as they live on the GPU.

`vao` has the static corner quad bound at location 0 and two views of `vbo` — offset by one
point from each other, both with an attribute divisor of 1 — at locations 1 and 2, so instance
`i` sees points `i` and `i+1`. That is why `capacity_bytes` always covers one point more than
`point_count` strictly needs: the `point_b` view reads one point past the last instance's start.
"""
mutable struct PolylineBuffer
    vao::UInt32
    vbo::UInt32
    point_count::Int32
    floats_per_point::Int32   # 2 = position only (solid), 3 = position + arc length (patterned)
    topology::PolylineTopology
    capacity_bytes::Int
    last_access_frame::Int64
end

"""
Number of instances to draw for `buffer` — one per segment.
"""
@inline function polyline_instance_count(buffer::PolylineBuffer)::Int32
    buffer.topology == DISJOINT_SEGMENTS && return buffer.point_count ÷ Int32(2)
    buffer.topology == POINT_MARKERS && return buffer.point_count
    return buffer.point_count - Int32(1)
end

const _polyline_buffers = Dict{UInt,PolylineBuffer}()

"""
    polyline_buffer_resident(key)::Bool

Whether the GPU already holds the geometry for `key`, so a caller may skip rebuilding the CPU
points and let the draw call bind the resident buffer instead.

**False under any backend that does not draw from these buffers.** The check exists so a trace that
has not changed costs a hash and nothing else, but the shortcut it guards is to pass an *empty*
point vector — which a vector backend has no way to interpret as "use what you already have". It
would simply draw nothing, and a plot that had been on screen (and so had filled the cache) would
silently export blank while one that had not exported fine.
"""
polyline_buffer_resident(key::UInt)::Bool = gl_active() && haskey(_polyline_buffers, key)

# Shared, immutable, one per context: the six corners of a segment quad. Every polyline VAO
# binds this same buffer at location 0 with divisor 0.
const _polyline_corner_vbo = Ref{UInt32}(0)

"""
Bytes of GPU memory the polyline buffers may hold before least-recently-used ones are dropped.

Sized for the data, not the framebuffers: at 8 bytes per point, 64 MB is about 8 million points
live at once, far past what any plot can usefully show.
"""
const POLYLINE_BUFFER_BUDGET_BYTES = Ref{Int64}(64 * 1024 * 1024)

"""
Frames a polyline buffer may go untouched before eviction. Matches the render-cache default;
see `RENDER_CACHE_MAX_IDLE_FRAMES` for why it is deliberately generous.
"""
const POLYLINE_BUFFER_MAX_IDLE_FRAMES = Ref{Int64}(600)

"""
    polyline_data_hash(x_data, y_data) -> UInt

A hash of the raw bits of both coordinate arrays, every one of them.

Full-pass and exact, unlike `Base.hash` on a large array, which samples O(log n) entries — a
sampled hash that misses a changed point leaves a stale trace on screen, which is a rendering
bug rather than a performance one. Reading the bits rather than the value keeps NaN gap markers
distinguishable and avoids `-0.0 == 0.0` folding two different buffers together.

It runs on every frame for every trace drawn, so it is built for speed (`words_hash`): two
coordinates per 64-bit word, eight independent lanes, the lanes mixed together at the end.
"""
function polyline_data_hash(x_data::Vector{Float32}, y_data::Vector{Float32})::UInt
    h = words_hash(y_data, words_hash(x_data, 0xcbf29ce484222325))
    return hash_finalize(h ⊻ UInt64(length(x_data))) % UInt  # the native width; the low half on a 32-bit system
end

# One FNV-1a step on a 64-bit word, with a shift so the high bits reach the low ones before the
# next word: a multiply only carries bits upward.
@inline hash_step(h::UInt64, word::UInt64)::UInt64 = (h = (h ⊻ word) * 0x00000100000001b3; h ⊻ (h >>> 29))

# MurmurHash3's finalizer: every input bit reaches every output bit.
@inline function hash_finalize(h::UInt64)::UInt64
    h ⊻= h >>> 33
    h *= 0xff51afd7ed558ccd
    h ⊻= h >>> 33
    h *= 0xc4ceb9fe1a85ec53
    return h ⊻ (h >>> 33)
end

"""
    plot_elements_hash(elements) -> UInt

A hash of plot elements **by content**, for a plot's render-cache key. `Base.hash` will not do: an
element is a struct holding arrays, which it hashes by identity, so data the caller edits in place
hashes the same and the cache goes on showing the old picture (elements share the caller's arrays —
see `float32_data`). Every `Float32` array field is hashed through `words_hash`, every point of it;
anything else through `hash`.
"""
function plot_elements_hash(elements::AbstractVector)::UInt
    h = UInt64(length(elements))
    for element in elements
        seed = h
        h = as_plot_element(element -> element_content_hash(element, seed), element)
    end
    return hash_finalize(h) % UInt
end

"""
    element_content_hash(element, seed) -> UInt64

One element's part of `plot_elements_hash`: its type, then each field — a `Float32` array through
`words_hash`, points and a mesh's faces through `plot3_bits_hash` (`Base.hash` samples a large
array), anything else through `hash`. Generated per element type, so each field is read as
its own type.
"""
@generated function element_content_hash(element, seed::UInt64)::UInt64
    steps = Expr[:(h = hash_step(seed, UInt64(objectid(element_type))))]
    for name in fieldnames(element)
        push!(steps, quote
            value = getfield(element, $(QuoteNode(name)))
            h = if value isa Array{Float32}
                words_hash(vec(value), h)
            elseif value isa Union{Vector{Point2f},Vector{NTuple{3,Int32}}}
                plot3_bits_hash(value, h)
            else
                hash_step(h, UInt64(hash(value)))
            end
        end)
    end
    return quote
        element_type = $element
        $(steps...)
        return h
    end
end

"""
    words_hash(values, seed) -> UInt64

`values`' bits, read two `Float32`s to a 64-bit word, through eight hash lanes that do not wait on
each other — one lane is a chain of multiplies, each waiting for the last, at about a quarter of
what the processor could do. Seven times faster than one lane over single values on a million
points. Not a stable format: only equality within one process means anything.
"""
function words_hash(values::Vector{Float32}, seed::UInt64)::UInt64
    n = length(values)
    words = n >>> 1
    Base.Cartesian.@nexprs 8 k -> (h_k = seed ⊻ (UInt64(k) * 0x9e3779b97f4a7c15))
    GC.@preserve values begin
        # Julia's array storage is at least 16-byte aligned, so whole words load aligned.
        p = Ptr{UInt64}(pointer(values))
        i = 1
        while i + 7 <= words
            Base.Cartesian.@nexprs 8 k -> (h_k = hash_step(h_k, unsafe_load(p, i + k - 1)))
            i += 8
        end
        while i <= words
            h_1 = hash_step(h_1, unsafe_load(p, i))
            i += 1
        end
    end
    isodd(n) && (h_2 = hash_step(h_2, UInt64(reinterpret(UInt32, @inbounds values[n]))))
    h = hash_finalize(h_1 ⊻ UInt64(n))
    Base.Cartesian.@nexprs 7 k -> (h = hash_step(h, h_{k + 1}))
    return hash_finalize(h)
end

"""
Create (once) the shared corner quad every polyline VAO reads at location 0.

Two triangles covering the unit segment: x runs 0->1 along it, y runs -1->1 across it.
"""
function polyline_corner_vbo()::UInt32
    _polyline_corner_vbo[] != 0 && return _polyline_corner_vbo[]

    corners = Point2f[
        Point2f(0.0f0, -1.0f0), Point2f(1.0f0, -1.0f0), Point2f(0.0f0, 1.0f0),
        Point2f(1.0f0, -1.0f0), Point2f(1.0f0, 1.0f0), Point2f(0.0f0, 1.0f0),
    ]

    vbo_ref = Ref{UInt32}(0)
    ModernGL.glGenBuffers(1, vbo_ref)
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, vbo_ref[])
    GC.@preserve corners ModernGL.glBufferData(
        ModernGL.GL_ARRAY_BUFFER, sizeof(corners), pointer(corners), ModernGL.GL_STATIC_DRAW)
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, 0)

    _polyline_corner_vbo[] = vbo_ref[]
    return _polyline_corner_vbo[]
end

"""
Point the VAO's three attributes at their buffers.

Locations must match `polyline_vertex_shader`'s `layout(location = ...)` declarations: this
binds by hand rather than by name, so nothing checks the agreement for us.
"""
function configure_polyline_vao!(vao::UInt32, vbo::UInt32, floats_per_point::Int, topology::PolylineTopology)
    point_stride = floats_per_point * sizeof(Float32)
    # How far the per-instance attributes advance: one point for a connected trace (so segments
    # share endpoints), two for independent segments. This one number is the whole difference
    # between drawing a polyline and drawing a bundle of separate lines.
    stride = Int32(point_stride * polyline_point_stride(topology))
    # Where the segment's *second* endpoint lives, relative to the first.
    #
    # Zero for POINT_MARKERS: there is one instance per point, so instance N would otherwise
    # point location 2 one point past the end of the buffer. The marker program never declares
    # that location, and drivers fetch only what the program uses — but an enabled array whose
    # last instance indexes out of range is undefined behaviour on paper, and aliasing it onto
    # the first endpoint costs nothing and removes the question.
    second_point = topology == POINT_MARKERS ? UInt(0) : UInt(point_stride)
    corner_stride = Int32(sizeof(Point2f))

    ModernGL.glBindVertexArray(vao)

    # location 0: corner quad, one per vertex (divisor 0)
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, polyline_corner_vbo())
    ModernGL.glEnableVertexAttribArray(0)
    ModernGL.glVertexAttribPointer(0, 2, ModernGL.GL_FLOAT, ModernGL.GL_FALSE, corner_stride, C_NULL)
    ModernGL.glVertexAttribDivisor(0, 0)

    # locations 1 and 2: the segment's endpoints, one pair per instance (divisor 1). Same buffer,
    # the second view starting one point in, so instance i reads points i and i+1.
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, vbo)
    ModernGL.glEnableVertexAttribArray(1)
    ModernGL.glVertexAttribPointer(1, 2, ModernGL.GL_FLOAT, ModernGL.GL_FALSE, stride, C_NULL)
    ModernGL.glVertexAttribDivisor(1, 1)

    ModernGL.glEnableVertexAttribArray(2)
    ModernGL.glVertexAttribPointer(2, 2, ModernGL.GL_FLOAT, ModernGL.GL_FALSE, stride, Ptr{Cvoid}(second_point))
    ModernGL.glVertexAttribDivisor(2, 1)

    # locations 3 and 4: the same pair of points' cumulative arc length, at offset 8 within each
    # point when the buffer carries it.
    #
    # A solid buffer has no third float, so both are pointed at the position data instead. The
    # values they then read are meaningless, and deliberately so: the fragment shader gates every
    # use of them behind `line_pattern > 0.5`, so a solid line never looks at them. Binding
    # something valid beats disabling the arrays and relying on GL's generic attribute fallback,
    # which is the failure mode `GL.generate_buffers` refuses unequal lengths to avoid.
    progress_offset = floats_per_point >= 3 ? UInt(2 * sizeof(Float32)) : UInt(0)
    ModernGL.glEnableVertexAttribArray(3)
    ModernGL.glVertexAttribPointer(3, 1, ModernGL.GL_FLOAT, ModernGL.GL_FALSE, stride, Ptr{Cvoid}(progress_offset))
    ModernGL.glVertexAttribDivisor(3, 1)

    ModernGL.glEnableVertexAttribArray(4)
    ModernGL.glVertexAttribPointer(4, 1, ModernGL.GL_FLOAT, ModernGL.GL_FALSE, stride, Ptr{Cvoid}(progress_offset + second_point))
    ModernGL.glVertexAttribDivisor(4, 1)

    ModernGL.glBindVertexArray(0)
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, 0)
    return nothing
end

"""
    polyline_buffer!(key, points) -> Union{PolylineBuffer,Nothing}

Fetch the GPU buffer holding `points`, uploading them only if `key` is not already resident.

`key` must be derived from the point contents (see [`polyline_data_hash`](@ref)); a hit means
the bytes on the GPU are already the bytes we would have sent, so the upload is skipped.

Reuses the existing allocation when the new data fits, and only calls `glBufferData` with a
fresh size when it does not — so a trace whose length is stable never reallocates, even when
its values change.
"""
function polyline_buffer!(key::UInt, points::Vector{Point2f};
    topology::PolylineTopology=CONNECTED_POLYLINE)::Union{PolylineBuffer,Nothing}
    return upload_polyline_buffer!(key, points, length(points), 2, topology)
end

"""
    polyline_buffer!(key, interleaved, point_count) -> Union{PolylineBuffer,Nothing}

Variant for patterned lines, whose points carry a third float: `(x, y, arc_length)` per point,
flat.
"""
function polyline_buffer!(key::UInt, interleaved::Vector{Float32}, point_count::Int;
    topology::PolylineTopology=CONNECTED_POLYLINE)::Union{PolylineBuffer,Nothing}
    return upload_polyline_buffer!(key, interleaved, point_count, 3, topology)
end

function upload_polyline_buffer!(key::UInt, data::Vector, point_count::Int, floats_per_point::Int,
    topology::PolylineTopology)::Union{PolylineBuffer,Nothing}
    gl_active() || return nothing
    # A line needs two points; a marker is one, and a scatter of one point is a marker to draw.
    point_count < (topology == POINT_MARKERS ? 1 : 2) && return nothing

    frame = _render_cache_frame[]

    existing = get(_polyline_buffers, key, nothing)
    if existing !== nothing
        existing.last_access_frame = frame
        return existing
    end

    required_bytes = sizeof(data)

    vao_ref = Ref{UInt32}(0)
    ModernGL.glGenVertexArrays(1, vao_ref)
    vbo_ref = Ref{UInt32}(0)
    ModernGL.glGenBuffers(1, vbo_ref)

    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, vbo_ref[])
    # GL_STATIC_DRAW: the whole point of this cache is that a given buffer is uploaded once and
    # then drawn many times. Data that actually changes arrives under a different key.
    GC.@preserve data ModernGL.glBufferData(
        ModernGL.GL_ARRAY_BUFFER, required_bytes, pointer(data), ModernGL.GL_STATIC_DRAW)
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, 0)

    configure_polyline_vao!(vao_ref[], vbo_ref[], floats_per_point, topology)

    buffer = PolylineBuffer(vao_ref[], vbo_ref[], Int32(point_count), Int32(floats_per_point),
        topology, required_bytes, frame)
    _polyline_buffers[key] = buffer
    return buffer
end

"""
Delete one polyline buffer's GL objects and drop it from the cache.
"""
function free_polyline_buffer!(key::UInt)
    buffer = get(_polyline_buffers, key, nothing)
    buffer === nothing && return nothing
    delete!(_polyline_buffers, key)

    if gl_active()
        buffer.vao != 0 && ModernGL.glDeleteVertexArrays(1, Ref(buffer.vao))
        buffer.vbo != 0 && ModernGL.glDeleteBuffers(1, Ref(buffer.vbo))
    end
    buffer.vao = 0
    buffer.vbo = 0
    return nothing
end

"""
Drop every polyline buffer, and every fill buffer (`fill_buffer.jl`). For context teardown,
alongside `clear_render_caches!`.
"""
function clear_polyline_buffers!()
    for key in collect(keys(_polyline_buffers))
        free_polyline_buffer!(key)
    end
    empty!(_polyline_buffers)
    clear_fill_buffers!()
    if gl_active() && _polyline_corner_vbo[] != 0
        ModernGL.glDeleteBuffers(1, Ref(_polyline_corner_vbo[]))
    end
    _polyline_corner_vbo[] = 0
    return nothing
end

"""
    evict_unused_polyline_buffers!()

Free point buffers nothing has drawn from recently. Call once per frame at a frame boundary,
next to [`evict_unused_render_caches!`](@ref) and for the same reason — this issues
`glDeleteBuffers`, which must not land in the middle of a frame's draws.

Same two passes as the render caches: idle-too-long, then least-recently-used down to
[`POLYLINE_BUFFER_BUDGET_BYTES`](@ref). The budget pass matters more here than it does for
framebuffers, because a zooming plot with decimation on generates a new key per frame (the
decimated point set is a function of the visible x-range) and would otherwise accumulate one
buffer per frame of the zoom.

Returns the number of buffers freed.
"""
function evict_unused_polyline_buffers!()::Int
    gl_active() || return 0
    freed_fills = evict_unused_fill_buffers!()
    isempty(_polyline_buffers) && return freed_fills

    frame = _render_cache_frame[]
    protected_after = frame - RENDER_CACHE_EVICTION_GRACE_FRAMES
    freed = 0

    max_idle = POLYLINE_BUFFER_MAX_IDLE_FRAMES[]
    for key in collect(keys(_polyline_buffers))
        buffer = _polyline_buffers[key]
        buffer.last_access_frame > protected_after && continue
        if frame - buffer.last_access_frame > max_idle
            free_polyline_buffer!(key)
            freed += 1
        end
    end

    budget = POLYLINE_BUFFER_BUDGET_BYTES[]
    total = Int64(0)
    for buffer in values(_polyline_buffers)
        total += buffer.capacity_bytes
    end
    if total > budget
        candidates = [(buffer.last_access_frame, key) for (key, buffer) in _polyline_buffers
                                                          if buffer.last_access_frame <= protected_after]
        sort!(candidates; by=first)
        for (_, key) in candidates
            total <= budget && break
            total -= _polyline_buffers[key].capacity_bytes
            free_polyline_buffer!(key)
            freed += 1
        end
    end

    return freed + freed_fills
end
