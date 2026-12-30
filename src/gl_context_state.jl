"""
OpenGL Context State Management

This module provides a simple state management system for OpenGL contexts,
allowing for framebuffer management, caching, and tracking of current OpenGL state.
"""
mutable struct GLContextState
    framebuffer_stack::Vector{UInt32}            # Stack of framebuffer bindings
    cache_framebuffers::Set{UInt32}              # Set of framebuffers that are caches
    current_framebuffer::UInt32                  # Current bound framebuffer
    viewport_stack::Vector{Tuple{Int32,Int32,Int32,Int32}}  # Stack of viewport states (x, y, width, height)
    current_viewport::Tuple{Int32,Int32,Int32,Int32}        # Current viewport state
    scissor_stack::Vector{Union{Nothing,Tuple{Int32,Int32,Int32,Int32}}}  # Stack of scissor states (nothing = disabled)
    current_scissor::Union{Nothing,Tuple{Int32,Int32,Int32,Int32}}        # Current scissor state (nothing = disabled)

    GLContextState() = new(UInt32[], Set{UInt32}(), 0, Tuple{Int32,Int32,Int32,Int32}[], (0, 0, 0, 0), Union{Nothing,Tuple{Int32,Int32,Int32,Int32}}[], nothing)
end

# Global GL state tracker
const GL_STATE = GLContextState()

"""
Initialize the GL state management system
"""
function initialize_gl_state!()
    empty!(GL_STATE.framebuffer_stack)
    empty!(GL_STATE.cache_framebuffers)
    empty!(GL_STATE.viewport_stack)
    empty!(GL_STATE.scissor_stack)

    # Get current framebuffer binding
    current_fbo = Ref{Int32}(0)
    ModernGL.glGetIntegerv(ModernGL.GL_FRAMEBUFFER_BINDING, current_fbo)
    GL_STATE.current_framebuffer = UInt32(current_fbo[])

    # Get current viewport
    viewport = Vector{Int32}(undef, 4)
    ModernGL.glGetIntegerv(ModernGL.GL_VIEWPORT, viewport)
    GL_STATE.current_viewport = (viewport[1], viewport[2], viewport[3], viewport[4])

    # Get current scissor state
    scissor_enabled = ModernGL.glIsEnabled(ModernGL.GL_SCISSOR_TEST)
    if scissor_enabled == ModernGL.GL_TRUE
        scissor_box = Vector{Int32}(undef, 4)
        ModernGL.glGetIntegerv(ModernGL.GL_SCISSOR_BOX, scissor_box)
        GL_STATE.current_scissor = (scissor_box[1], scissor_box[2], scissor_box[3], scissor_box[4])
    else
        GL_STATE.current_scissor = nothing
    end
end

"""
    initialize_gl_state_headless!(width::Int32, height::Int32)

Seed the GL state tracker for a frame rendered without an OpenGL context. Same effect as
`initialize_gl_state!`, but the values are supplied instead of queried from the driver.
"""
function initialize_gl_state_headless!(width::Int32, height::Int32)
    empty!(GL_STATE.framebuffer_stack)
    empty!(GL_STATE.cache_framebuffers)
    empty!(GL_STATE.viewport_stack)
    empty!(GL_STATE.scissor_stack)

    GL_STATE.current_framebuffer = 0
    GL_STATE.current_viewport = (Int32(0), Int32(0), width, height)
    GL_STATE.current_scissor = nothing
    return nothing
end

"""
A snapshot of the GL state tracker, as [`snapshot_gl_state`](@ref) takes it.
"""
struct GLStateSnapshot
    framebuffer_stack::Vector{UInt32}
    cache_framebuffers::Set{UInt32}
    current_framebuffer::UInt32
    viewport_stack::Vector{Tuple{Int32,Int32,Int32,Int32}}
    current_viewport::Tuple{Int32,Int32,Int32,Int32}
    scissor_stack::Vector{Union{Nothing,Tuple{Int32,Int32,Int32,Int32}}}
    current_scissor::Union{Nothing,Tuple{Int32,Int32,Int32,Int32}}
end

"""
    snapshot_gl_state()::GLStateSnapshot
    restore_gl_state!(snapshot)

Save and put back the GL state tracker.

`GL_STATE` is one global shared by everything drawing on this thread. A headless or vector render
seeds it for its own surface with [`initialize_gl_state_headless!`](@ref), which empties the
framebuffer, viewport and scissor stacks — so a render started from *inside* a live frame hands the
frame back a tracker describing the export instead of the window.

The consequence is not theoretical. The next `pop_viewport!` restores the export's rectangle as a
real `glViewport`, and the rest of the frame is drawn into a corner of the screen at the wrong
size. Any render that reseeds the tracker must bracket itself with these.

Only the bookkeeping is saved; the driver's own state is untouched. This is not a substitute for
the push/pop pairs that keep the two in step.
"""
snapshot_gl_state()::GLStateSnapshot = GLStateSnapshot(
    copy(GL_STATE.framebuffer_stack),
    copy(GL_STATE.cache_framebuffers),
    GL_STATE.current_framebuffer,
    copy(GL_STATE.viewport_stack),
    GL_STATE.current_viewport,
    copy(GL_STATE.scissor_stack),
    GL_STATE.current_scissor,
)

function restore_gl_state!(snapshot::GLStateSnapshot)
    empty!(GL_STATE.framebuffer_stack)
    append!(GL_STATE.framebuffer_stack, snapshot.framebuffer_stack)
    empty!(GL_STATE.cache_framebuffers)
    union!(GL_STATE.cache_framebuffers, snapshot.cache_framebuffers)
    GL_STATE.current_framebuffer = snapshot.current_framebuffer

    empty!(GL_STATE.viewport_stack)
    append!(GL_STATE.viewport_stack, snapshot.viewport_stack)
    GL_STATE.current_viewport = snapshot.current_viewport

    empty!(GL_STATE.scissor_stack)
    append!(GL_STATE.scissor_stack, snapshot.scissor_stack)
    GL_STATE.current_scissor = snapshot.current_scissor
    return nothing
end

"""
    clear_color_buffer(red, green, blue, alpha; depth=false)

Clear the current render target to a solid color, optionally clearing the depth buffer too.
Components that render into their own framebuffer call this rather than clearing directly, so
the operation goes through the backend like every other drawing primitive.
"""
clear_color_buffer(red::Float32, green::Float32, blue::Float32, alpha::Float32; depth::Bool=false) =
    clear_color_buffer(current_backend(), red, green, blue, alpha; depth=depth)

clear_color_buffer(::RenderBackend, ::Float32, ::Float32, ::Float32, ::Float32; depth::Bool=false) = nothing

function clear_color_buffer(::GLBackend, red::Float32, green::Float32, blue::Float32, alpha::Float32; depth::Bool=false)
    GL.flush_pending!()  # recorded quads are drawn with the state they were recorded under
    ModernGL.glClearColor(red * alpha, green * alpha, blue * alpha, alpha)
    buffer_bits = depth ? (ModernGL.GL_COLOR_BUFFER_BIT | ModernGL.GL_DEPTH_BUFFER_BIT) : ModernGL.GL_COLOR_BUFFER_BIT
    # glClear honours the write masks: with depth writes off, the depth buffer is silently kept.
    depth && ModernGL.glDepthMask(ModernGL.GL_TRUE)
    ModernGL.glClear(buffer_bits)
    return nothing
end

"""
Push the current framebuffer onto the stack and bind a new one, suspending the scissor clip until
the matching [`pop_framebuffer!`](@ref).

A scissor rectangle belongs to the surface that was bound when it was set. Binding another one
does not clear it in GL, so an enclosing clip stayed enabled with a rectangle that means nothing in
the new surface — usually outside it, scissoring the whole render away. Every framebuffer-caching
view had to remember to suspend it, and the ones that did not were worked around by drawing their
whole subtree twice (`embed_scaled_view`'s former warm-up pass). Clips set while the framebuffer is
bound nest inside the suspension as usual.
"""
function push_framebuffer!(new_framebuffer::UInt32)
    GL.flush_pending!()  # recorded quads are drawn with the state they were recorded under
    push!(GL_STATE.framebuffer_stack, GL_STATE.current_framebuffer)
    GL_STATE.current_framebuffer = new_framebuffer
    gl_active() && (GL.count_framebuffer_bind!(); ModernGL.glBindFramebuffer(ModernGL.GL_FRAMEBUFFER, new_framebuffer))
    # The suspension `without_scissor_clip` makes, opened here and closed by `pop_framebuffer!`.
    push!(GL_STATE.scissor_stack, GL_STATE.current_scissor)
    GL_STATE.current_scissor = nothing
    gl_active() && ModernGL.glDisable(ModernGL.GL_SCISSOR_TEST)
    begin_clip(current_backend(), nothing)
    return nothing
end

"""
Pop the previous framebuffer from the stack and restore it, with the scissor clip
[`push_framebuffer!`](@ref) suspended.
"""
function pop_framebuffer!()
    GL.flush_pending!()  # recorded quads are drawn with the state they were recorded under
    if !isempty(GL_STATE.framebuffer_stack)
        # Restore the clip `push_framebuffer!` suspended, before the surface it belongs to is bound
        # again; the order does not matter to GL, but it keeps the two stacks nesting.
        pop_scissor!()
        previous_framebuffer = pop!(GL_STATE.framebuffer_stack)
        GL_STATE.current_framebuffer = previous_framebuffer
        gl_active() && (GL.count_framebuffer_bind!(); ModernGL.glBindFramebuffer(ModernGL.GL_FRAMEBUFFER, previous_framebuffer))
    else
        log_warning("Attempting to pop from empty framebuffer stack")
    end
end

"""
Push the current viewport onto the stack and set a new one
"""
function push_viewport!(x::Int32, y::Int32, width::Int32, height::Int32)
    GL.flush_pending!()  # recorded quads are drawn with the state they were recorded under
    push!(GL_STATE.viewport_stack, GL_STATE.current_viewport)
    GL_STATE.current_viewport = (x, y, width, height)
    gl_active() && ModernGL.glViewport(x, y, width, height)
end

"""
Pop the previous viewport from the stack and restore it
"""
function pop_viewport!()
    GL.flush_pending!()  # recorded quads are drawn with the state they were recorded under
    if !isempty(GL_STATE.viewport_stack)
        previous_viewport = pop!(GL_STATE.viewport_stack)
        GL_STATE.current_viewport = previous_viewport
        gl_active() && ModernGL.glViewport(previous_viewport[1], previous_viewport[2], previous_viewport[3], previous_viewport[4])
    else
        log_warning("Attempting to pop from empty viewport stack")
    end
end

"""
Intersect two axis-aligned rectangles given as `(x, y, width, height)` tuples,
returning their overlap as a `(x, y, width, height)` tuple. A non-overlapping pair
yields zero width and/or height. Shared by the render scissor stack (pixel space)
and the input clip stack (effective-point space) so the two can never drift.
"""
function intersect_rect(a::Tuple{T,T,T,T}, b::Tuple{T,T,T,T}) where {T<:Real}
    ax, ay, aw, ah = a
    bx, by, bw, bh = b
    ix = max(ax, bx)
    iy = max(ay, by)
    iright = min(ax + aw, bx + bw)
    itop = min(ay + ah, by + bh)
    return (ix, iy, max(zero(T), iright - ix), max(zero(T), itop - iy))
end

"""
Push the current scissor rect onto the stack and set a new one, intersected with
the currently active scissor rect (if any) so nested clips can only shrink the
effective region, never grow it. All inputs/outputs are in absolute pixel space.
"""
function push_scissor!(x::Int32, y::Int32, width::Int32, height::Int32)
    GL.flush_pending!()  # recorded quads are drawn with the state they were recorded under
    push!(GL_STATE.scissor_stack, GL_STATE.current_scissor)

    previous = GL_STATE.current_scissor
    new_rect = previous === nothing ? (x, y, width, height) : intersect_rect((x, y, width, height), previous)

    GL_STATE.current_scissor = new_rect
    if gl_active()
        ModernGL.glEnable(ModernGL.GL_SCISSOR_TEST)
        GL.count_scissor_change!()
        ModernGL.glScissor(new_rect[1], new_rect[2], new_rect[3], new_rect[4])
    end
    begin_clip(current_backend(), new_rect)
end

"""
Pop the previous scissor rect from the stack and restore it. If no scissor was
active before the corresponding push, disables the scissor test.

The restore re-enables `GL_SCISSOR_TEST` rather than assuming it is still on: the matching
push may have been `without_scissor_clip`, which disables it outright, and a restore that only
reset the rect would leave clipping off for the rest of the frame.
"""
function pop_scissor!()
    GL.flush_pending!()  # recorded quads are drawn with the state they were recorded under
    if !isempty(GL_STATE.scissor_stack)
        end_clip(current_backend())
        previous_scissor = pop!(GL_STATE.scissor_stack)
        GL_STATE.current_scissor = previous_scissor
        if gl_active()
            if previous_scissor === nothing
                ModernGL.glDisable(ModernGL.GL_SCISSOR_TEST)
            else
                ModernGL.glEnable(ModernGL.GL_SCISSOR_TEST)
                GL.count_scissor_change!()
                ModernGL.glScissor(previous_scissor[1], previous_scissor[2], previous_scissor[3], previous_scissor[4])
            end
        end
    else
        log_warning("Attempting to pop from empty scissor stack")
    end
end

"""
Run `f` with a scissor clip active for `(x, y, width, height)` (absolute pixel space),
intersected with any enclosing scissor region via `push_scissor!`. The previous scissor
state is always restored afterward, even if `f` throws.

# Example
```julia
with_scissor_clip(x, y, width, height) do
    interpret_view(content, ...)
end
```
"""
function with_scissor_clip(f::F, x::Int32, y::Int32, width::Int32, height::Int32) where {F}
    push_scissor!(x, y, width, height)
    try
        f()
    finally
        pop_scissor!()
    end
end

"""
Run `f` with scissor clipping suspended, restoring the enclosing scissor rect (or the disabled
state) afterwards even if `f` throws.

This exists for components that refresh an offscreen framebuffer and then blit it: the refresh
must not inherit the caller's clip, or the *cached texture* ends up clipped at whatever
coordinates happened to be active when it was rendered, and the clip then travels with the
texture into every later frame. `push_framebuffer!` now suspends it itself, so a view binding its
own framebuffer is covered; this remains for drawing that must escape a clip without one.
"""
function without_scissor_clip(f::F) where {F}
    GL.flush_pending!()  # recorded quads are drawn with the state they were recorded under
    push!(GL_STATE.scissor_stack, GL_STATE.current_scissor)
    GL_STATE.current_scissor = nothing
    gl_active() && ModernGL.glDisable(ModernGL.GL_SCISSOR_TEST)
    # Balances the `end_clip` the `pop_scissor!` below will issue: suspension is a nesting level
    # like any other to a backend that brackets clips.
    begin_clip(current_backend(), nothing)
    try
        f()
    finally
        pop_scissor!()
    end
end

"""
Get the current framebuffer binding
"""
function get_current_framebuffer()::UInt32
    return GL_STATE.current_framebuffer
end

"""
Get the current viewport state
"""
function get_current_viewport()::Tuple{Int32,Int32,Int32,Int32}
    return GL_STATE.current_viewport
end

"""
Get the current scissor state (nothing if scissor testing is currently disabled)
"""
function get_current_scissor()::Union{Nothing,Tuple{Int32,Int32,Int32,Int32}}
    return GL_STATE.current_scissor
end

"""
Check if a framebuffer is a cache framebuffer
"""
function is_cache_framebuffer(framebuffer::UInt32)::Bool
    return framebuffer in GL_STATE.cache_framebuffers
end

"""
Register a framebuffer as a cache framebuffer
"""
function register_cache_framebuffer!(framebuffer::UInt32)
    push!(GL_STATE.cache_framebuffers, framebuffer)
end

"""
Cleanup function to remove framebuffer from tracking when deleted
"""
function unregister_cache_framebuffer!(framebuffer::UInt32)
    delete!(GL_STATE.cache_framebuffers, framebuffer)
end


"""
    enable_alpha_blending!()

Turn on Fugl's blending for the current context: straight colour over premultiplied targets (see
the note above). Every context Fugl renders with must call this once after it is made current.
"""
function enable_alpha_blending!()
    ModernGL.glEnable(ModernGL.GL_BLEND)
    ModernGL.glBlendFuncSeparate(ModernGL.GL_SRC_ALPHA, ModernGL.GL_ONE_MINUS_SRC_ALPHA,
        ModernGL.GL_ONE, ModernGL.GL_ONE_MINUS_SRC_ALPHA)
    return nothing
end

"""
    with_premultiplied_blending(f)

Run `f` — the draw of a texture that a Fugl render target produced — blending its colour as
already premultiplied, then return to [`enable_alpha_blending!`](@ref)'s rule.
"""
function with_premultiplied_blending(f::F) where {F}
    # What was recorded before is drawn with the usual rule, what `f` records with this one.
    GL.flush_pending!()
    ModernGL.glBlendFunc(ModernGL.GL_ONE, ModernGL.GL_ONE_MINUS_SRC_ALPHA)
    try
        f()
    finally
        GL.flush_pending!()
        enable_alpha_blending!()
    end
end
