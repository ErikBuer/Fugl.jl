"""
Render backends.

`interpret_view` is layout and drawing fused into one pass. Which *drawing* actually happens
is selected by the backend held in `CURRENT_BACKEND`, so the same view tree can be rasterized
by OpenGL, discarded entirely, or (later) serialized to a vector format such as SVG or PDF.

Every drawing primitive takes the backend as its first argument and has:

- a `::GLBackend` method carrying the OpenGL implementation,
- a `::RenderBackend` fallback that does nothing.

A backend therefore only has to implement the primitives it cares about; anything it does not
implement is silently skipped. Components never mention a backend — they keep calling the
argument-less `draw_*` wrapper, which forwards to `current_backend()`.

`NullBackend` is the "draw into nothing" backend. It exists so the whole pipeline (view
construction, layout, text shaping, geometry generation) can run during precompilation and
JuliaC image generation, where there is no OpenGL context at all.
"""

"""
    RectangleCorners(top_left, bottom_left, bottom_right, top_right)

The four corners of a quad, as the rectangle primitives (`draw_rectangle`,
`draw_rounded_rectangle`, ...) take them. Usually an upright rectangle, made by
`generate_rectangle_vertices`; a turned or projected one (a 3D box's pane) is four corners too.
Iterating gives the corners in field order — the order the flat batch's corner colours and texture
coordinates follow.
"""
struct RectangleCorners
    top_left::Point2f
    bottom_left::Point2f
    bottom_right::Point2f
    top_right::Point2f
end

"""
    RectangleCorners(points::AbstractVector{Point2f})

The corners from a vector of four points, taken in field order.
"""
function RectangleCorners(points::AbstractVector{Point2f})
    length(points) == 4 || throw(ArgumentError("A rectangle has four corners, not $(length(points))."))
    return RectangleCorners(points[1], points[2], points[3], points[4])
end

Base.length(::RectangleCorners) = 4
Base.eltype(::Type{RectangleCorners}) = Point2f
Base.getindex(corners::RectangleCorners, i::Int)::Point2f = getfield(corners, i)
Base.iterate(corners::RectangleCorners, i::Int=1) = i > 4 ? nothing : (getfield(corners, i), i + 1)
abstract type RenderBackend end

"""
Draw with OpenGL. The default, and what `run` and `screenshot` install.
"""
struct GLBackend <: RenderBackend end

"""
Draw nothing. Backend-independent CPU work (layout, text shaping, geometry generation) still
runs, so this covers the same code paths as a real render without touching OpenGL.
"""
struct NullBackend <: RenderBackend end

# `CURRENT_BACKEND` and `current_backend` are in `backends/current_backend.jl`, after the vector
# backends: the backend is one of a closed set of types, and the set needs all of them.

"""
    gl_active()::Bool

Whether the current backend issues OpenGL calls. Used by the few places that manage GL state
(framebuffer/viewport/scissor stacks, texture caches) rather than draw geometry.
"""
gl_active() = CURRENT_BACKEND[] isa GLBackend

"""
    with_backend(f::Function, backend::RenderBackend)

Run `f` with `backend` selected, restoring the previous backend afterwards even if `f` throws.

This is what makes export from inside a running UI possible: swap the backend, interpret a
subtree, swap back.

```julia
with_backend(NullBackend()) do
    interpret_view(canvas, x, y, width, height, projection_matrix, cursor, window_size)
end
```
"""
function with_backend(f::F, backend::RenderBackend) where {F}
    previous_backend = CURRENT_BACKEND[]
    CURRENT_BACKEND[] = backend
    try
        return f()
    finally
        CURRENT_BACKEND[] = previous_backend
    end
end

"""
    vector_output(backend)::Bool

Whether the backend records resolution-independent geometry.

A vector backend cannot use the offscreen-framebuffer caches that `Plot`, `Rotate`, `TextBox`
and friends rasterize into: there is no texture to blit, and the content would be emitted at the
framebuffer's origin rather than where the component actually sits. Those components ask this
(through [`cached_draw`](@ref)) and render their content directly at its final position instead — which is also what a vector
target wants, since caching a texture buys nothing when the output is a list of shapes.
"""
vector_output(::RenderBackend) = false

"""
    begin_local_clip(backend, rect)
    with_local_clip(f, rect)

Clip to `rect` expressed in the *current drawing coordinates*, rather than in the device pixels
the scissor stack uses.

A vector backend has no viewport to measure against, and the point-to-pixel scale a caller would
have to recover is not well defined once its content is drawn inside a transform group. Callers
that know their clip rectangle in point space use this on their [`vector_output`](@ref) path and
the scissor stack on the raster one.

Closed by `end_clip`, which is shared with the scissor bracketing.
"""
begin_local_clip(::RenderBackend, rect) = nothing

function with_local_clip(f::F, rect) where {F}
    begin_local_clip(current_backend(), rect)
    try
        return f()
    finally
        end_clip(current_backend())
    end
end

"""
    begin_group(backend, transform::NTuple{6,Float32})
    end_group(backend)

Bracket a group of drawing whose coordinates are mapped by an affine `transform`.

`transform` is `(a, b, c, d, e, f)`, taking a local point to `(a*x + c*y + e, b*x + d*y + f)` —
the same ordering as an SVG `matrix()`, and enough for the translate, scale and rotate that
components need. [`affine_translate`](@ref), [`affine_scale`](@ref), [`affine_rotate`](@ref) and
[`affine_compose`](@ref) build them.

Only vector backends can honour this. `GLBackend` transforms geometry through the projection
matrix and by rendering into offscreen targets instead, so it ignores the pair — components use
this only on the [`vector_output`](@ref) path they take *instead* of that offscreen path.
"""
begin_group(::RenderBackend, ::NTuple{6,Float32}) = nothing
end_group(::RenderBackend) = nothing

"""
The affine that changes nothing.
"""
const AFFINE_IDENTITY = (1.0f0, 0.0f0, 0.0f0, 1.0f0, 0.0f0, 0.0f0)

"""
    affine_translate(dx, dy)::NTuple{6,Float32}
"""
affine_translate(dx::Float32, dy::Float32) = (1.0f0, 0.0f0, 0.0f0, 1.0f0, dx, dy)

"""
    affine_scale(scale)::NTuple{6,Float32}
"""
affine_scale(scale::Float32) = (scale, 0.0f0, 0.0f0, scale, 0.0f0, 0.0f0)

"""
    affine_rotate(degrees)::NTuple{6,Float32}

Rotation by `degrees` in the *drawing* space, where y grows downward — so a positive angle turns
clockwise on screen. Callers working in data space (y up, CCW) negate their angle first.
"""
function affine_rotate(degrees::Float32)
    radians = deg2rad(degrees)
    cosine = Float32(cos(radians))
    sine = Float32(sin(radians))
    return (cosine, sine, -sine, cosine, 0.0f0, 0.0f0)
end

"""
    affine_compose(outer, inner)::NTuple{6,Float32}

The affine applying `inner` first and then `outer`, matching how nested SVG transforms compose.
"""
function affine_compose(outer::NTuple{6,Float32}, inner::NTuple{6,Float32})
    a1, b1, c1, d1, e1, f1 = outer
    a2, b2, c2, d2, e2, f2 = inner
    return (
        a1 * a2 + c1 * b2,
        b1 * a2 + d1 * b2,
        a1 * c2 + c1 * d2,
        b1 * c2 + d1 * d2,
        a1 * e2 + c1 * f2 + e1,
        b1 * e2 + d1 * f2 + f1,
    )
end

"""
    affine_apply(transform, x, y)::Tuple{Float32,Float32}
"""
function affine_apply(transform::NTuple{6,Float32}, x::Float32, y::Float32)
    a, b, c, d, e, f = transform
    return (a * x + c * y + e, b * x + d * y + f)
end

"""
    affine_inverse(transform)::NTuple{6,Float32}

The inverse map, or [`AFFINE_IDENTITY`](@ref) for a degenerate transform — a zero scale collapses
the group to nothing, and there is no meaningful preimage to hand back.
"""
function affine_inverse(transform::NTuple{6,Float32})
    a, b, c, d, e, f = transform
    determinant = a * d - b * c
    abs(determinant) <= eps(Float32) && return AFFINE_IDENTITY
    return (
        d / determinant,
        -b / determinant,
        -c / determinant,
        a / determinant,
        (c * f - d * e) / determinant,
        (b * e - a * f) / determinant,
    )
end

"""
    begin_clip(backend, rect)
    end_clip(backend)

Bracket a clipped region, called from the scissor stack so a backend that expresses clipping
structurally can follow it.

`rect` is the active scissor region in absolute device pixels with a bottom-left origin — GL's
convention — or `nothing` when clipping is suspended. The two always come in balanced pairs,
including the suspension `without_scissor_clip` performs, so a backend may open and close a
nesting level on them unconditionally.

Raster backends ignore both: `GLBackend` has already set `glScissor`, and `NullBackend` clips
nothing.
"""
begin_clip(::RenderBackend, ::Union{Tuple{Int32,Int32,Int32,Int32},Nothing}) = nothing
end_clip(::RenderBackend) = nothing

# Opt-out switch for FreeType, independent of whether the library happens to be usable.
const FREETYPE_ENABLED = Ref(true)

"""
    freetype_initialized()::Bool

Whether FreeType's native library has actually been initialized.

`FT_Init_FreeType` runs from `FreeType.Abstraction`'s `__init__`, and JuliaC generates its static
image *without* running module initializers. Calling into an uninitialized FreeType from there
segfaults the compiler — which cannot be caught, so it has to be predicted instead.
"""
freetype_initialized() = Abstraction.initialized()

"""
    freetype_active()::Bool

Whether real font faces may be loaded and measured. When false, all font lookups return
[`STUB_FONT`](@ref) and glyph metrics are synthesized (see components/text/stub_font.jl), which
keeps every text code path compiling without touching the native library.
"""
freetype_active() = FREETYPE_ENABLED[] && freetype_initialized()

"""
    render_headless(ui_function; width=1280f0, height=800f0, freetype=true)

Build and interpret one full frame of `ui_function` with [`NullBackend`](@ref): no OpenGL
context and no window are required. With `freetype=false`, FreeType is never called either.

This is the entry point for precompilation workloads. It sets up the pieces of frame state
that `run` normally supplies — DPI scaling, GL state tracking, projection matrix — and
restores everything afterwards.
"""
function render_headless(
    ui_function::F;
    width::Float32=1280.0f0,
    height::Float32=800.0f0,
    freetype::Bool=true
) where {F<:Function}  # `F`: an argument only passed on (here to a closure) is compiled for `Function` otherwise
    saved_dpi_scaling = CURRENT_DPI_SCALING[]
    saved_freetype = FREETYPE_ENABLED[]
    saved_gl_state = snapshot_gl_state()
    FREETYPE_ENABLED[] = freetype
    try
        with_backend(NullBackend()) do
            dpi_scaling = create_dpi_scaling_ref()
            update_dpi_scaling!(dpi_scaling, round(Int, width), round(Int, height), round(Int, width), round(Int, height))
            set_current_dpi_scaling!(dpi_scaling)

            initialize_gl_state_headless!(Int32(round(width)), Int32(round(height)))
            reset_input_clip!()

            projection_matrix = get_orthographic_matrix(0.0f0, width, height, 0.0f0, -1.0f0, 1.0f0)

            root_view::AbstractView = ui_function()
            interpret_view(
                root_view,
                0.0f0, 0.0f0, width, height,
                projection_matrix,
                Point2f(-1.0f0, -1.0f0),
                Size(width, height)
            )
            render_overlays()
        end
    finally
        FREETYPE_ENABLED[] = saved_freetype
        CURRENT_DPI_SCALING[] = saved_dpi_scaling
        restore_gl_state!(saved_gl_state)
    end
    return nothing
end

"""
    reset_all_caches!()

Drop every cached resource and reset per-frame global state.

Precompilation and JuliaC image generation serialize whatever globals are reachable when they
finish. Font faces hold FreeType pointers, textures hold OpenGL names, and the glyph atlas
holds a 64 MB matrix — none of which survive being baked into an image. Workloads must call
this before they end.

Registered shader initializers and overlay functions are deliberately left alone: those are
per-session registrations owned by module `__init__`s.
"""
function reset_all_caches!()
    clear_font_cache!()
    clear_glyph_atlas!()
    clear_texture_cache!()
    clear_render_caches!()
    clear_text_batch!()
    clear_scratch_pools!()
    empty!(MARKDOWN_PARSE_CACHE)
    empty!(MARKDOWN_CODE_CACHE)
    # Each holds a `Callback` (its plot's refit), which a package image would keep with its pointer
    # zeroed — and the precompile workload draws 3D plots.
    empty!(SURFACE_LAST_PROJECTIONS)

    CURRENT_DPI_SCALING[] = nothing
    reset_content_scale!()
    reset_text_raster_mode!()

    empty!(GL_STATE.framebuffer_stack)
    empty!(GL_STATE.cache_framebuffers)
    empty!(GL_STATE.viewport_stack)
    empty!(GL_STATE.scissor_stack)
    GL_STATE.current_framebuffer = 0
    GL_STATE.current_viewport = (Int32(0), Int32(0), Int32(0), Int32(0))
    GL_STATE.current_scissor = nothing

    return nothing
end
