#TODO the current caching requires the state of the component to be user managed.
# If we derive a number for the components place in the view hierarchy, we can use caching even for components that are not user managed (state).

mutable struct RenderCache
    framebuffer::Union{UInt32,Nothing}     # OpenGL framebuffer object
    color_texture::Union{UInt32,Nothing}   # Color texture
    depth_texture::Union{UInt32,Nothing}   # Depth texture (optional)
    cache_width::Int32                      # Cached framebuffer width
    cache_height::Int32                     # Cached framebuffer height
    is_valid::Bool                          # Whether cache is valid
    last_content_hash::UInt                 # Hash of content for change detection
    last_access::Float64                    # Timestamp of last access (for cleanup)
    last_access_frame::Int64                # Frame number of last access (for eviction)

    RenderCache() = new(nothing, nothing, nothing, 0, 0, false, 0x0, time(), _render_cache_frame[])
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
blit stretches it back over the view, so a capped cache is only softer, never misplaced.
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

"""
What [`refresh_render_cache!`](@ref) found: an area of no pixels (`CACHE_EMPTY`), no framebuffer
to be had (`CACHE_UNAVAILABLE`), a framebuffer whose picture is out of date (`CACHE_STALE`), or
one to blit as it is (`CACHE_FRESH`).
"""
@enum RenderCacheStatus CACHE_EMPTY CACHE_UNAVAILABLE CACHE_STALE CACHE_FRESH

"""
    refresh_render_cache!(cache, content_hash, width, height, with_depth)::RenderCacheStatus

Bring `cache` up to date for a view of `width` × `height` points, short of drawing into it:
whether its picture still holds, and if not its framebuffer made — or made again at a new size, or
with the depth buffer it lacks — and the content hash recorded. The part of [`cached_draw`](@ref)
that does not depend on what is drawn, and so is compiled once.

The picture holds while the content hash and the size in pixels are what they were, and the
framebuffer still exists — a window resize on macOS can take it away. Where the view is drawn is
not asked: the picture is drawn at the framebuffer's origin, so a view that only moves is blitted
at its new place.
"""
function refresh_render_cache!(cache::RenderCache, content_hash::UInt, width::Float32, height::Float32,
    with_depth::Bool)::RenderCacheStatus
    # In device pixels, so the texture is blitted one texel to a pixel.
    width_pixels, height_pixels = render_cache_pixel_size(width, height, render_scale())
    (width_pixels > 0 && height_pixels > 0) || return CACHE_EMPTY

    framebuffer = cache.framebuffer
    fits = cache.cache_width == width_pixels && cache.cache_height == height_pixels
    if framebuffer !== nothing && fits && cache.is_valid && cache.last_content_hash == content_hash &&
       is_framebuffer_valid(framebuffer)
        return CACHE_FRESH
    end

    if framebuffer === nothing || !fits || (with_depth && cache.depth_texture === nothing)
        new_framebuffer, color_texture, depth_texture = try
            create_render_framebuffer(width_pixels, height_pixels; with_depth=with_depth)
        catch e
            @warn "Failed to create a render cache's framebuffer: $e"
            return CACHE_UNAVAILABLE
        end
        # The framebuffer and textures it had. Without OpenGL there were none.
        gl_active() && framebuffer !== nothing && cleanup_render_cache(cache)
        cache.framebuffer = new_framebuffer
        cache.color_texture = color_texture
        cache.depth_texture = depth_texture
        cache.cache_width = width_pixels
        cache.cache_height = height_pixels
    end

    # Without OpenGL the ids are all zero and there is no picture to blit: the entry stays invalid,
    # so every frame draws its content again.
    cache.is_valid = gl_active()
    cache.last_content_hash = content_hash
    return CACHE_STALE
end

"""
    cached_draw(draw, cache_id, content_hash, x, y, width, height, projection_matrix;
        background=(0, 0, 0, 0), with_depth=false, cached=true)

Draw a view through its render cache: into a framebuffer of its own when `content_hash` or its
size has changed, and from that framebuffer's texture otherwise. `cache_id` names the cache, and
is kept in the view's state (see `PlotState`'s `cache_id` for why it must be stable).

`content_hash` covers everything the picture depends on. Where the view is drawn is not part of
it: a view that only moves — in a scrolling page — is blitted at its new place, not drawn again.
A `draw` whose picture does depend on its place (it captures the cursor's position, say) puts
that in the hash.

`draw(x, y, width, height, projection_matrix)` draws the content in the rectangle and with the
projection it is handed — the framebuffer's own, with the origin at its corner, or the view's own
when there is no framebuffer to draw into. It draws no background: the framebuffer is cleared to
`background`, and where there is none `background` is drawn as a rectangle first (not at all when
it is transparent, as it is by default).

The content is drawn straight to its place, uncached:

- on a vector backend ([`vector_output`](@ref)), which has no texture to blit, and where content
  drawn into the cache's framebuffer would land at that framebuffer's origin;
- with `cached=false`;
- when the framebuffer cannot be made.

`with_depth` gives the framebuffer a depth buffer, cleared with the colour;
[`drawing_into_depth_cache`](@ref) tells `draw` whether it has one. A scissor clip around the view
does not reach into the framebuffer (`push_framebuffer!` suspends it); it clips the blit.

```julia
cached_draw(view.state.cache_id, content_hash, x, y, width, height, projection_matrix;
    background=view.style.background_color) do x, y, width, height, projection_matrix
    draw_my_content(view, x, y, width, height, projection_matrix)
end
```
"""
function cached_draw(draw::F, cache_id::UInt64, content_hash::UInt, x::Float32, y::Float32, width::Float32,
    height::Float32, projection_matrix::Mat4{Float32};
    background=(0.0f0, 0.0f0, 0.0f0, 0.0f0), with_depth::Bool=false, cached::Bool=true) where {F}
    # Styles disagree on whether a colour is a `Vec4` or a plain tuple.
    color = Vec4{Float32}(background[1], background[2], background[3], background[4])

    if !cached || vector_output(current_backend())
        draw_uncached(draw, color, x, y, width, height, projection_matrix)
        return nothing
    end

    cache = get_render_cache(cache_id)
    status = refresh_render_cache!(cache, content_hash, width, height, with_depth)
    status == CACHE_EMPTY && return nothing
    if status == CACHE_UNAVAILABLE
        draw_uncached(draw, color, x, y, width, height, projection_matrix)
        return nothing
    end

    if status == CACHE_STALE
        push_framebuffer!(something(cache.framebuffer))
        push_viewport!(Int32(0), Int32(0), cache.cache_width, cache.cache_height)
        try
            clear_color_buffer(color[1], color[2], color[3], color[4]; depth=with_depth)
            # In points, like the view's own, so the content is drawn as it would be in place.
            framebuffer_projection = get_orthographic_matrix(0.0f0, width, height, 0.0f0, -1.0f0, 1.0f0)
            draw(0.0f0, 0.0f0, width, height, framebuffer_projection)
        finally
            # Whatever `draw` threw, or every later frame draws into this framebuffer.
            pop_viewport!()
            pop_framebuffer!()
        end
    end

    blit_render_cache(cache, x, y, width, height, projection_matrix)
    return nothing
end

# [`cached_draw`](@ref) with no framebuffer. The background is a rectangle here: a clear would
# mean the whole page, or the whole window.
function draw_uncached(draw::F, color::Vec4{Float32}, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32}) where {F}
    if color[4] > 0.0f0
        draw_rectangle(current_backend(), generate_rectangle_vertices(x, y, width, height), color, projection_matrix)
    end
    draw(x, y, width, height, projection_matrix)
    return nothing
end

"""
    blit_render_cache(cache, x, y, width, height, projection_matrix)

Draw `cache`'s texture over the rectangle, if it holds a picture. Without OpenGL it never does
(`refresh_render_cache!`), and nothing is drawn.
"""
function blit_render_cache(cache::RenderCache, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32})
    texture = cache.color_texture
    (cache.is_valid && texture !== nothing) || return nothing
    draw_cached_texture(current_backend(), texture, x, y, width, height, projection_matrix)
    return nothing
end

"""
    drawing_into_depth_cache(cache_id)::Bool

Whether what is drawn now goes into `cache_id`'s framebuffer, and that has a depth buffer: true
inside the `draw` of a [`cached_draw`](@ref) with `with_depth=true` on the GL backend, false where
that `draw` is called to draw straight to its place — a vector export, or a framebuffer that could
not be made — and so must sort what it draws itself.
"""
function drawing_into_depth_cache(cache_id::UInt64)::Bool
    gl_active() || return false
    cache = get(_render_caches, cache_id, nothing)
    cache === nothing && return false
    return cache.depth_texture !== nothing && cache.framebuffer === get_current_framebuffer()
end
