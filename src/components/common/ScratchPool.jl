"""
    ScratchPool{T}()

Buffers a draw builds, uses and drops — a 3D plot's primitive list, a mesh of screen primitives,
a line plot's batch — kept for the next draw instead of left to the garbage collector. A redrawn
plot otherwise rebuilds them from empty every frame, growing each a `push!` at a time: most of
what a frame allocates while a plot is dragged or its data streams in.

`take_scratch!` hands out an empty one (a new one when none is free), `give_back_scratch!` returns
it. Each `take` gets its own buffer, so draws that nest — a plot inside a plot's legend — never
share one. A buffer must not be used after it is given back, so only give back what nothing keeps:
everything these hold is copied on its way out (`glBufferData`, the flat batch, a vector
backend's text) before the call that drew it returns. A buffer not given back, because the draw
threw, is only garbage.

The pools are global and taken under a spin lock, since a vector export may run off the render
thread. `clear_scratch_pools!` empties them; `reset_all_caches!` calls it, so a precompile workload
leaves no buffers in the package image.
"""
struct ScratchPool{T}
    free::Vector{T}
    lock::Threads.SpinLock
end

ScratchPool{T}() where {T} = ScratchPool{T}(T[], Threads.SpinLock())

"""Buffers a pool keeps at most: enough for the draws that nest, no more held for good."""
const SCRATCH_POOL_CAPACITY = 8

"""Empty a buffer for its next use, keeping its storage. A pooled type that is not a `Vector` defines one."""
empty_scratch!(buffer::Vector) = empty!(buffer)

"""
    take_scratch!(pool) -> buffer

An empty buffer from `pool`, or a new one. Return it with `give_back_scratch!`.
"""
function take_scratch!(pool::ScratchPool{T})::T where {T}
    lock(pool.lock)
    buffer = isempty(pool.free) ? nothing : pop!(pool.free)
    unlock(pool.lock)
    buffer === nothing && return T()
    return buffer
end

"""
    give_back_scratch!(pool, buffer)

Return `buffer` to `pool`, emptied. Nothing may use it afterwards.
"""
function give_back_scratch!(pool::ScratchPool{T}, buffer::T)::Nothing where {T}
    empty_scratch!(buffer)
    lock(pool.lock)
    length(pool.free) < SCRATCH_POOL_CAPACITY && push!(pool.free, buffer)
    unlock(pool.lock)
    return nothing
end

"""Drop every buffer `pool` keeps."""
function clear_scratch_pool!(pool::ScratchPool)::Nothing
    lock(pool.lock)
    empty!(pool.free)
    unlock(pool.lock)
    return nothing
end

"""
Drop every pool's buffers. The pools are defined beside the code that uses them, after this file;
**a new pool joins this list**, so that `reset_all_caches!` leaves nothing in a package image.
"""
function clear_scratch_pools!()::Nothing
    clear_scratch_pool!(TRIANGLE_MESH_SCRATCH)
    clear_scratch_pool!(LINE_BATCH_SCRATCH)
    clear_scratch_pool!(POINT2F_SCRATCH)
    clear_scratch_pool!(FLOAT32_SCRATCH)
    clear_scratch_pool!(PLOT3_PRIMITIVE_SCRATCH)
    clear_scratch_pool!(TEXT_LINE_SCRATCH)
    return nothing
end
