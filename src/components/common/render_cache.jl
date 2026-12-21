#TODO the current caching requires the state of the component to be user managed.
# If we derive a number for the components place in the view hierarchy, we can use caching even for components that are not user managed (state).

mutable struct RenderCache
    framebuffer::Union{UInt32,Nothing}     # OpenGL framebuffer object
    color_texture::Union{UInt32,Nothing}   # Color texture
    depth_texture::Union{UInt32,Nothing}   # Depth texture (optional)
    cache_width::Int32                      # Cached framebuffer width
    cache_height::Int32                     # Cached framebuffer height
    is_valid::Bool                          # Whether cache is valid
    last_bounds::Tuple{Float32,Float32,Float32,Float32}  # Last render bounds
    last_content_hash::UInt                 # Hash of content for change detection
    last_access::Float64                    # Timestamp of last access (for cleanup)
    last_access_frame::Int64                # Frame number of last access (for eviction)

    RenderCache() = new(nothing, nothing, nothing, 0, 0, false, (0.0f0, 0.0f0, 0.0f0, 0.0f0), 0x0, time(), _render_cache_frame[])
end

# Global cache storage - maps cache IDs to their caches
const _render_caches = Dict{UInt64,RenderCache}()

# Frame counter driving cache eviction. Advanced once per frame by `begin_render_cache_frame!`.
const _render_cache_frame = Ref{Int64}(0)

# Global counter for generating unique cache IDs
const _cache_id_counter = Ref{UInt64}(0)

"""
Generate a unique cache ID for a component
"""
function generate_cache_id()::UInt64
    _cache_id_counter[] += 1
    return _cache_id_counter[]
end

"""
Clean up OpenGL resources for a single cache entry
"""
function cleanup_render_cache(cache::RenderCache)
    # A blit of this cache's texture may still be waiting to be drawn.
    flush_draws!()
    if !gl_active()
        # Nothing was allocated on the GPU, so there is nothing to delete.
        cache.framebuffer = nothing
        cache.color_texture = nothing
        cache.depth_texture = nothing
        cache.is_valid = false
        return
    end
    # Id 0 is GL's "no object": a headless render records it, and it was never allocated.
    if cache.framebuffer !== nothing && cache.framebuffer != 0
        # Unregister from tracking before deleting
        unregister_cache_framebuffer!(cache.framebuffer)
        framebuffer_ref = Ref{UInt32}(cache.framebuffer)
        ModernGL.glDeleteFramebuffers(1, framebuffer_ref)
    end
    if cache.color_texture !== nothing && cache.color_texture != 0
        texture_ref = Ref{UInt32}(cache.color_texture)
        ModernGL.glDeleteTextures(1, texture_ref)
    end
    if cache.depth_texture !== nothing && cache.depth_texture != 0
        texture_ref = Ref{UInt32}(cache.depth_texture)
        ModernGL.glDeleteTextures(1, texture_ref)
    end
    cache.framebuffer = nothing
    cache.color_texture = nothing
    cache.depth_texture = nothing
    cache.is_valid = false
end

"""
Largest number of pixels one render cache's framebuffer may hold (64 MB of RGBA8).

A view zoomed far into — a plot card on a sheet magnified until it is many screens across — asks
for a framebuffer the size of the whole view, nearly all of it off screen. Past the driver's
texture limit that framebuffer cannot be made at all, and well before it one cache would eat the
whole of [`RENDER_CACHE_BUDGET_BYTES`](@ref).
"""
const RENDER_CACHE_MAX_PIXELS = Ref{Int64}(4096 * 4096)

# The driver's largest framebuffer side, asked once (0 until a context has answered).
const GL_MAX_FRAMEBUFFER_SIDE = Ref{Int32}(0)

function max_framebuffer_side()::Int32
    if GL_MAX_FRAMEBUFFER_SIDE[] == 0 && gl_active()
        texture_size = Ref{Int32}(0)
        renderbuffer_size = Ref{Int32}(0)
        viewport_dims = Vector{Int32}(undef, 2)
        ModernGL.glGetIntegerv(ModernGL.GL_MAX_TEXTURE_SIZE, texture_size)
        ModernGL.glGetIntegerv(ModernGL.GL_MAX_RENDERBUFFER_SIZE, renderbuffer_size)
        ModernGL.glGetIntegerv(ModernGL.GL_MAX_VIEWPORT_DIMS, viewport_dims)
        side = minimum(s for s in (texture_size[], renderbuffer_size[], viewport_dims[1], viewport_dims[2]) if s > 0; init=typemax(Int32))
        GL_MAX_FRAMEBUFFER_SIDE[] = side == typemax(Int32) ? Int32(8192) : side
    end
    return GL_MAX_FRAMEBUFFER_SIDE[] == 0 ? typemax(Int32) : GL_MAX_FRAMEBUFFER_SIDE[]
end

"""
    render_cache_pixel_size(width_points, height_points, scale_factor) -> (width, height)

The framebuffer size a view of `width_points × height_points` caches itself at: its size in
device pixels, scaled down uniformly when that would exceed the driver's largest framebuffer or
[`RENDER_CACHE_MAX_PIXELS`](@ref). The view renders into it with a projection in points and the
blit stretches it back over the view, so a capped cache is only softer, never misplaced. The
width and height of the bounds handed to `should_invalidate_cache`/`update_cache!` must be these
numbers, since those compare the bounds against the framebuffer's size.
"""
function render_cache_pixel_size(width_points::Real, height_points::Real, scale_factor::Real)::Tuple{Int32,Int32}
    width = Float64(width_points) * Float64(scale_factor)
    height = Float64(height_points) * Float64(scale_factor)
    (width > 0 && height > 0) || return (Int32(round(max(width, 0.0))), Int32(round(max(height, 0.0))))
    side = Float64(max_framebuffer_side())
    shrink = min(1.0, side / width, side / height, sqrt(RENDER_CACHE_MAX_PIXELS[] / (width * height)))
    return (Int32(clamp(floor(width * shrink), 1, side)), Int32(clamp(floor(height * shrink), 1, side)))
end

"""
Create a framebuffer with color and optional depth texture
Returns (framebuffer_id, color_texture_id, depth_texture_id)
"""
function create_render_framebuffer(width::Int32, height::Int32; with_depth::Bool=false)::Tuple{UInt32,UInt32,Union{UInt32,Nothing}}
    # Without a GL context there is no framebuffer to render into. Returning zero ids keeps
    # callers on their "render content directly" path (see `is_framebuffer_valid`).
    gl_active() || return (UInt32(0), UInt32(0), nothing)

    # Generate framebuffer
    framebuffer_ref = Ref{UInt32}(0)
    ModernGL.glGenFramebuffers(1, framebuffer_ref)
    framebuffer = framebuffer_ref[]

    # Push current framebuffer onto stack and bind the new one.
    # Everything from here on runs under try/finally: the completeness check below throws, and
    # an early return would strand the pushed entry on the global framebuffer stack forever
    # (GL_STATE is only reset by `initialize_gl_state!`), so every later `pop_framebuffer!`
    # would restore the wrong target and all subsequent rendering — this frame and every frame
    # after — would go somewhere unintended.
    push_framebuffer!(framebuffer)

    color_texture = UInt32(0)
    depth_texture = nothing
    complete = false
    try
        # Create color texture
        color_texture_ref = Ref{UInt32}(0)
        ModernGL.glGenTextures(1, color_texture_ref)
        color_texture = color_texture_ref[]
        ModernGL.glBindTexture(ModernGL.GL_TEXTURE_2D, color_texture)
        ModernGL.glTexImage2D(ModernGL.GL_TEXTURE_2D, 0, ModernGL.GL_RGBA8, width, height, 0, ModernGL.GL_RGBA, ModernGL.GL_UNSIGNED_BYTE, C_NULL)
        ModernGL.glTexParameteri(ModernGL.GL_TEXTURE_2D, ModernGL.GL_TEXTURE_MIN_FILTER, ModernGL.GL_LINEAR)
        ModernGL.glTexParameteri(ModernGL.GL_TEXTURE_2D, ModernGL.GL_TEXTURE_MAG_FILTER, ModernGL.GL_LINEAR)
        ModernGL.glFramebufferTexture2D(ModernGL.GL_FRAMEBUFFER, ModernGL.GL_COLOR_ATTACHMENT0, ModernGL.GL_TEXTURE_2D, color_texture, 0)

        # Create depth texture if requested
        if with_depth
            depth_texture_ref = Ref{UInt32}(0)
            ModernGL.glGenTextures(1, depth_texture_ref)
            depth_texture = depth_texture_ref[]
            ModernGL.glBindTexture(ModernGL.GL_TEXTURE_2D, depth_texture)
            ModernGL.glTexImage2D(ModernGL.GL_TEXTURE_2D, 0, ModernGL.GL_DEPTH_COMPONENT24, width, height, 0, ModernGL.GL_DEPTH_COMPONENT, ModernGL.GL_FLOAT, C_NULL)
            ModernGL.glTexParameteri(ModernGL.GL_TEXTURE_2D, ModernGL.GL_TEXTURE_MIN_FILTER, ModernGL.GL_LINEAR)
            ModernGL.glTexParameteri(ModernGL.GL_TEXTURE_2D, ModernGL.GL_TEXTURE_MAG_FILTER, ModernGL.GL_LINEAR)
            ModernGL.glFramebufferTexture2D(ModernGL.GL_FRAMEBUFFER, ModernGL.GL_DEPTH_ATTACHMENT, ModernGL.GL_TEXTURE_2D, depth_texture, 0)
        end

        complete = ModernGL.glCheckFramebufferStatus(ModernGL.GL_FRAMEBUFFER) == ModernGL.GL_FRAMEBUFFER_COMPLETE
        complete && register_cache_framebuffer!(framebuffer)
    finally
        # Restore previous framebuffer binding and unbind texture, whatever happened above.
        pop_framebuffer!()
        ModernGL.glBindTexture(ModernGL.GL_TEXTURE_2D, 0)

        # An incomplete framebuffer is unusable and nothing else holds a reference to these
        # ids, so drop them here rather than leaking one set per attempt — a failure caused by
        # the requested size recurs every frame until the size changes.
        if !complete
            ModernGL.glDeleteFramebuffers(1, Ref(framebuffer))
            color_texture != 0 && ModernGL.glDeleteTextures(1, Ref(color_texture))
            depth_texture !== nothing && ModernGL.glDeleteTextures(1, Ref(depth_texture))
        end
    end

    complete || error("Framebuffer not complete! (requested $(width)x$(height))")

    return (framebuffer, color_texture, depth_texture)
end

"""
Get or create a render cache for the given cache ID.
"""
function get_render_cache(cache_id::UInt64)::RenderCache
    if !haskey(_render_caches, cache_id)
        _render_caches[cache_id] = RenderCache()
    end
    cache = _render_caches[cache_id]
    cache.last_access = time()
    cache.last_access_frame = _render_cache_frame[]
    return cache
end

"""
Check if a framebuffer is still valid and complete
"""
function is_framebuffer_valid(framebuffer_id::UInt32)::Bool
    if framebuffer_id == 0 || !gl_active()
        return false
    end

    # Check if the framebuffer object still exists
    is_framebuffer = ModernGL.glIsFramebuffer(framebuffer_id)
    if !is_framebuffer
        return false
    end

    # Bind and check completeness
    current_fbo = Ref{Int32}(0)
    ModernGL.glGetIntegerv(ModernGL.GL_FRAMEBUFFER_BINDING, current_fbo)

    ModernGL.glBindFramebuffer(ModernGL.GL_FRAMEBUFFER, framebuffer_id)
    is_complete = ModernGL.glCheckFramebufferStatus(ModernGL.GL_FRAMEBUFFER) == ModernGL.GL_FRAMEBUFFER_COMPLETE

    # Restore previous framebuffer
    ModernGL.glBindFramebuffer(ModernGL.GL_FRAMEBUFFER, current_fbo[])

    return is_complete
end

"""
Check if a cache needs to be invalidated based on content hash and bounds.
Each component should provide its own content_hash_func that captures all
the state that affects rendering.
"""
function should_invalidate_cache(cache::RenderCache, content_hash::UInt, bounds::Tuple{Float32,Float32,Float32,Float32})::Bool
    # Check if cache exists and is valid
    if !cache.is_valid || cache.framebuffer === nothing
        return true
    end

    # Check if framebuffer is still valid (important for window resize on macOS)
    if !is_framebuffer_valid(cache.framebuffer)
        return true
    end

    # Check if size changed
    current_width = Int32(round(bounds[3]))  # Use round() for consistent sizing
    current_height = Int32(round(bounds[4]))  # Use round() for consistent sizing
    if cache.cache_width != current_width || cache.cache_height != current_height
        return true
    end

    # Check if bounds changed (with small tolerance for floating point precision)
    bounds_tolerance = 1.0f0
    if abs(cache.last_bounds[1] - bounds[1]) > bounds_tolerance ||
       abs(cache.last_bounds[2] - bounds[2]) > bounds_tolerance ||
       abs(cache.last_bounds[3] - bounds[3]) > bounds_tolerance ||
       abs(cache.last_bounds[4] - bounds[4]) > bounds_tolerance
        return true
    end

    # Check if content changed
    if cache.last_content_hash != content_hash
        return true
    end

    return false
end

"""
Update a cache that keeps the framebuffer it has with a new content hash and bounds.
"""
update_cache!(cache::RenderCache, content_hash::UInt, bounds::Tuple{Float32,Float32,Float32,Float32}) =
    update_cache!(cache, something(cache.framebuffer), something(cache.color_texture), cache.depth_texture,
        content_hash, bounds)

"""
Update a cache with new framebuffer, content hash, and bounds
"""
function update_cache!(cache::RenderCache, framebuffer::UInt32, color_texture::UInt32, depth_texture::Union{UInt32,Nothing},
    content_hash::UInt, bounds::Tuple{Float32,Float32,Float32,Float32})
    # Without GL the ids are all zero and there is nothing to reuse or free. Record the geometry
    # so callers can still push a viewport, but leave the entry invalid so every frame re-renders
    # its content instead of blitting a texture that does not exist.
    if !gl_active()
        cache.framebuffer = framebuffer
        cache.color_texture = color_texture
        cache.depth_texture = depth_texture
        cache.cache_width = Int32(round(bounds[3]))
        cache.cache_height = Int32(round(bounds[4]))
        cache.is_valid = false
        cache.last_bounds = bounds
        cache.last_content_hash = content_hash
        cache.last_access = time()
        cache.last_access_frame = _render_cache_frame[]
        return
    end

    # Clean up old framebuffer if it exists
    if cache.framebuffer !== nothing && cache.framebuffer != framebuffer
        cleanup_render_cache(cache)
    end

    cache.framebuffer = framebuffer
    cache.color_texture = color_texture
    cache.depth_texture = depth_texture
    cache.cache_width = Int32(round(bounds[3]))  # Pixel, not points
    cache.cache_height = Int32(round(bounds[4])) # Pixel, not points
    cache.is_valid = true
    cache.last_bounds = bounds
    cache.last_content_hash = content_hash
    cache.last_access = time()
    cache.last_access_frame = _render_cache_frame[]
end

"""
Manually invalidate a render cache to force re-render on next frame
"""
function invalidate_render_cache!(cache::RenderCache)
    cache.is_valid = false
end

"""
Clean up render cache for a specific cache ID
"""
function cleanup_render_cache_id!(cache_id::UInt64)
    if haskey(_render_caches, cache_id)
        cache = _render_caches[cache_id]
        cleanup_render_cache(cache)
        delete!(_render_caches, cache_id)
    end
end

"""
Clear all render caches and free associated OpenGL resources.
Call this when the OpenGL context is being destroyed or recreated.
"""
function clear_render_caches!()
    for (cache_id, cache) in _render_caches
        cleanup_render_cache(cache)
    end
    empty!(_render_caches)
    # The polar plot's CPU copies of its traces' points, kept alongside its render cache.
    clear_polar_point_cache!()
end

"""
Clean up old caches that haven't been accessed recently.
Call this periodically to prevent memory leaks from unused caches.
"""
function cleanup_stale_render_caches!(max_age_seconds::Float64=300.0)
    current_time = time()
    stale_ids = UInt64[]

    for (cache_id, cache) in _render_caches
        if current_time - cache.last_access > max_age_seconds
            push!(stale_ids, cache_id)
        end
    end

    for cache_id in stale_ids
        cleanup_render_cache_id!(cache_id)
    end

    if !isempty(stale_ids)
        @info "Cleaned up $(length(stale_ids)) stale render caches"
    end
end

"""
Frames a cache may go untouched before it is eligible for eviction.

Generous on purpose. A cache is only "touched" on frames where the view that owns it is
actually interpreted, and a view nested inside *another* view's valid framebuffer cache is
not interpreted at all — a plot drawn inside a cached canvas goes untouched for as long as
the canvas stays valid. Evicting such a cache is harmless (nothing is on screen that depends
on it; it simply re-renders when its parent next invalidates), but doing it eagerly turns
every parent invalidation into a full rebuild of every child. The default holds roughly ten
seconds at 60 fps.
"""
const RENDER_CACHE_MAX_IDLE_FRAMES = Ref{Int64}(600)

"""
Soft budget, in bytes, for the GPU memory held by all render-cache framebuffers.

Exceeding it evicts least-recently-used caches — oldest `last_access_frame` first — until the
total is back under, so a pathological number of live caches cannot grow without bound even
while every one of them is younger than [`RENDER_CACHE_MAX_IDLE_FRAMES`](@ref).
"""
const RENDER_CACHE_BUDGET_BYTES = Ref{Int64}(256 * 1024 * 1024)

"""
How often (in frames) [`evict_unused_render_caches!`](@ref) actually sweeps.

The sweep walks the whole cache dict, which is cheap but pointless to repeat every frame — a
cache that has been idle for 600 frames is no more urgent to free 15 frames later.
"""
const RENDER_CACHE_SWEEP_INTERVAL = Ref{Int64}(15)

# Caches touched within this many frames are never evicted, whatever the budget says. Evicting
# a cache the current frame is still using would delete a framebuffer out from under a draw
# that has already been issued against it.
const RENDER_CACHE_EVICTION_GRACE_FRAMES = Int64(2)

"""
Advance the render-cache frame counter. Call once per frame, before any view is interpreted.
"""
function begin_render_cache_frame!()
    _render_cache_frame[] += 1
    return nothing
end

"""
Estimated GPU bytes held by `cache`'s framebuffer attachments (RGBA8 colour, plus a 32-bit
depth attachment when present).
"""
function render_cache_bytes(cache::RenderCache)::Int64
    cache.framebuffer === nothing && return Int64(0)
    pixels = Int64(cache.cache_width) * Int64(cache.cache_height)
    bytes = pixels * 4
    cache.depth_texture !== nothing && (bytes += pixels * 4)
    return bytes
end

"""
    evict_unused_render_caches!()

Free render caches nothing is drawing from any more. Call once per frame, at a frame boundary.

Two passes, both least-recently-used by `last_access_frame`:

1. anything idle longer than [`RENDER_CACHE_MAX_IDLE_FRAMES`](@ref) is dropped;
2. if the survivors still exceed [`RENDER_CACHE_BUDGET_BYTES`](@ref), the oldest are dropped
   until they don't.

Neither pass touches a cache used within the last [`RENDER_CACHE_EVICTION_GRACE_FRAMES`] frames.

Without this, `_render_caches` only ever grows: entries are added by `get_render_cache` and
removed by nothing short of `clear_render_caches!` at context teardown. That is survivable
while every cache id is stable and long-lived, and unbounded as soon as one isn't — a
transient id (a state struct rebuilt per frame, a closed modal, a deleted element) strands its
framebuffer and colour texture on the GPU for the rest of the session.

Must run on the render thread, between frames, for the reason spelled out at the top of
`gl_resources.jl`: `glDeleteFramebuffers`/`glDeleteTextures` landing mid-frame can pull
storage out from under draws already issued.

Returns the number of caches evicted.
"""
function evict_unused_render_caches!()::Int
    gl_active() || return 0
    isempty(_render_caches) && return 0

    frame = _render_cache_frame[]
    interval = RENDER_CACHE_SWEEP_INTERVAL[]
    (interval > 1 && frame % interval != 0) && return 0

    protected_after = frame - RENDER_CACHE_EVICTION_GRACE_FRAMES
    evicted = 0

    # Pass 1: idle too long.
    max_idle = RENDER_CACHE_MAX_IDLE_FRAMES[]
    idle_ids = UInt64[]
    for (cache_id, cache) in _render_caches
        cache.last_access_frame > protected_after && continue
        if frame - cache.last_access_frame > max_idle
            push!(idle_ids, cache_id)
        end
    end
    for cache_id in idle_ids
        cleanup_render_cache_id!(cache_id)
        evicted += 1
    end

    # Pass 2: over budget.
    budget = RENDER_CACHE_BUDGET_BYTES[]
    total = Int64(0)
    for cache in values(_render_caches)
        total += render_cache_bytes(cache)
    end
    if total > budget
        candidates = [(cache.last_access_frame, cache_id) for (cache_id, cache) in _render_caches
                      if cache.last_access_frame <= protected_after]
        sort!(candidates; by=first)
        for (_, cache_id) in candidates
            total <= budget && break
            total -= render_cache_bytes(_render_caches[cache_id])
            cleanup_render_cache_id!(cache_id)
            evicted += 1
        end
    end

    return evicted
end

"""
Get cache statistics for debugging/monitoring
"""
function get_render_cache_stats()
    total_caches = length(_render_caches)
    valid_caches = count(cache -> cache.is_valid, values(_render_caches))
    current_time = time()
    recent_caches = count(cache -> current_time - cache.last_access < 60.0, values(_render_caches))

    return (
        total_caches=total_caches,
        valid_caches=valid_caches,
        invalid_caches=total_caches - valid_caches,
        recent_caches=recent_caches
    )
end

draw_cached_texture(::RenderBackend, ::UInt32, ::Float32, ::Float32, ::Float32, ::Float32, ::Mat4{Float32}) = nothing


"""
    draw_cached_texture(backend, texture_id, x, y, width, height, projection_matrix)

Composite a texture rendered by a cached view back over the area `(x, y, width, height)`, in
points, that it was rendered for.

The texture is `round(width * render_scale())` pixels wide, which is how every caller sizes its
framebuffer, and it is drawn at exactly that many device pixels starting on a whole pixel — one
texel to one pixel, so linear filtering reproduces it unchanged. Rounding in *points* instead,
which is what this once did, lands the quad between pixels whenever the scale is not 1, and
flooring the width to a whole point stretched it; either smears every glyph in the texture across
two pixels.

The texture holds premultiplied colour (see `enable_alpha_blending!`), and is blended as such.
"""
function draw_cached_texture(::GLBackend, texture_id::UInt32, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32})
    scale = render_scale()
    left = Float32(round(x * scale)) / scale
    top = Float32(round(y * scale)) / scale
    right = left + max(1.0f0, Float32(round(width * scale))) / scale
    bottom = top + max(1.0f0, Float32(round(height * scale))) / scale

    positions = Point2f[
        Point2f(left, bottom),
        Point2f(left, top),
        Point2f(right, top),
        Point2f(right, bottom)
    ]

    # The framebuffer's first row is the bottom of what was drawn into it.
    texturecoordinates = Vec2{Float32}[
        Vec2{Float32}(0.0f0, 0.0f0),
        Vec2{Float32}(0.0f0, 1.0f0),
        Vec2{Float32}(1.0f0, 1.0f0),
        Vec2{Float32}(1.0f0, 0.0f0)
    ]

    white = Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0)

    # Recorded with the blend rule switched, and so drawn before it is switched back: a blit is a
    # batch of its own, ending the ones on either side.
    with_premultiplied_blending() do
        record_flat_quad!(positions, (white, white, white, white), Tuple(texturecoordinates), QUAD_MODE_TEXTURE,
            projection_matrix, texture_id)
    end
    return nothing
end
