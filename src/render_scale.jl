const CONTENT_SCALE_STACK = Float32[]
const CURRENT_CONTENT_SCALE = Ref{Float32}(1.0f0)

"""
    content_scale()::Float32

The scale of the subtree currently being rendered, relative to the window's own point space.
`1.0f0` everywhere except inside a [`with_content_scale`](@ref) block.
"""
@inline content_scale()::Float32 = CURRENT_CONTENT_SCALE[]

"""
    render_scale()::Float32

Device pixels per layout point for the subtree currently being rendered: the window's
`manual_scale * system_dpi_ratio`, times any ambient [`content_scale`](@ref).

This is what glyph rasterization, framebuffer sizing and pixel snapping should use. Outside a
[`with_content_scale`](@ref) block it is exactly `manual_scale * system_dpi_ratio`.
"""
@inline function render_scale()::Float32
    dpi_scaling = get_current_dpi_scaling()
    return dpi_scaling[].manual_scale * get_system_dpi_ratio(dpi_scaling) * CURRENT_CONTENT_SCALE[]
end

"""
    push_content_scale!(scale::Float32)

Multiply the ambient content scale by `scale` for the subtree about to be rendered. Nested pushes
compose, so a scaled subtree containing another scaled subtree behaves the way the geometry does.
Prefer [`with_content_scale`](@ref), which cannot leak a push.
"""
function push_content_scale!(scale::Float32)
    push!(CONTENT_SCALE_STACK, CURRENT_CONTENT_SCALE[])
    CURRENT_CONTENT_SCALE[] = CURRENT_CONTENT_SCALE[] * scale
    return nothing
end

"""
    pop_content_scale!()

Restore the ambient content scale saved by the matching [`push_content_scale!`](@ref).
"""
function pop_content_scale!()
    if isempty(CONTENT_SCALE_STACK)
        log_warning("Attempting to pop from empty content scale stack")
        CURRENT_CONTENT_SCALE[] = 1.0f0
        return nothing
    end
    CURRENT_CONTENT_SCALE[] = pop!(CONTENT_SCALE_STACK)
    return nothing
end

"""
    with_content_scale(f, scale::Float32)

Run `f` with the ambient content scale multiplied by `scale`, restoring the previous value
afterwards even if `f` throws.

```julia
with_content_scale(pixels_per_mm) do
    interpret_view(card, 0f0, 0f0, width_points, height_points, projection, cursor, window_size)
end
```
"""
function with_content_scale(f::F, scale::Float32) where {F}
    push_content_scale!(scale)
    try
        f()
    finally
        pop_content_scale!()
    end
end

"""
    reset_content_scale!()

Drop any pushed content scale. Called when a frame is torn down mid-render (see
`reset_all_caches!`) so a throw inside an embedded subtree cannot leave later frames scaled.
"""
function reset_content_scale!()
    empty!(CONTENT_SCALE_STACK)
    CURRENT_CONTENT_SCALE[] = 1.0f0
    return nothing
end


"""
Half-width, in device pixels, of the anti-aliasing transition band. `smoothstep(-aa, aa, dist)` in
the rounded-rectangle shaders spans twice this, so the default of `0.75` fades an edge over 1.5
device pixels. Settable so a display or a user preference can tune it; it is deliberately not part
of any component's style.
"""
const ANTI_ALIASING_DEVICE_PIXELS = Ref{Float32}(0.75f0)

"""
    anti_aliasing_width_points()::Float32

[`ANTI_ALIASING_DEVICE_PIXELS`](@ref) expressed in the layout units the geometry currently being
drawn is in — device pixels divided by [`render_scale`](@ref). This is what a draw primitive
should hand its shader, in place of any width coming from a style.
"""
@inline anti_aliasing_width_points()::Float32 = ANTI_ALIASING_DEVICE_PIXELS[] / render_scale()

"""
    resolve_anti_aliasing_width(style_value::Float32)::Float32

[`anti_aliasing_width_points`](@ref), honouring a style's `anti_aliasing_width` field as an on/off
switch: a `style_value` of zero (or less) means the caller wants a sharp edge and gets one,
anything else gets the global width. The field's magnitude is ignored — see the note above.

Named to avoid colliding with the `anti_aliasing_width` parameter the draw primitives already
take, which is exactly the value being reinterpreted here.
"""
@inline resolve_anti_aliasing_width(style_value::Float32)::Float32 =
    style_value > 0.0f0 ? anti_aliasing_width_points() : 0.0f0

"""
    set_anti_aliasing_width!(device_pixels::Float32)

Set the global anti-aliasing half-width in device pixels. Clamped to a sane range: zero disables
anti-aliasing everywhere, and beyond a couple of pixels edges read as blur rather than smoothing.
"""
function set_anti_aliasing_width!(device_pixels::Float32)
    ANTI_ALIASING_DEVICE_PIXELS[] = clamp(device_pixels, 0.0f0, 4.0f0)
    return nothing
end

"""
    scaled_projection(projection_matrix::Mat4{Float32}, origin_x::Float32, origin_y::Float32, scale::Float32)::Mat4{Float32}

A projection matrix for a subtree whose own point space is `scale` times smaller than the parent's
and whose origin sits at `(origin_x, origin_y)` in the parent's point space — that is, local point
`(u, v)` lands at parent point `(origin_x + u * scale, origin_y + v * scale)`.

Composing the parent projection with that affine map is what lets an embedded subtree lay out in
zoom-independent design units: the zoom lives in the matrix (and in [`content_scale`](@ref) for
rasterization), never in the numbers the layout code sees.
"""
function scaled_projection(projection_matrix::Mat4{Float32}, origin_x::Float32, origin_y::Float32, scale::Float32)::Mat4{Float32}
    return projection_with_affine(projection_matrix,
        affine_compose(affine_translate(origin_x, origin_y), affine_scale(scale)))
end

"""
    embed_scaled_view(view::AbstractView, origin_x::Float32, origin_y::Float32,
                      width_points::Float32, height_points::Float32,
                      scale::Float32, projection_matrix::Mat4{Float32};
                      cursor_position::Point2f=Point2f(0.0f0, 0.0f0),
                      window_size::Size=Size(0.0f0, 0.0f0))

Render `view` as an independently-scaled subtree: laid out in its own point space of
`width_points × height_points` at origin `(origin_x, origin_y)` in the caller's point space, with
every local point covering `scale` of the caller's points.

The layout numbers are therefore independent of `scale` — the same tree at any zoom resolves to
the same rectangles, only mapped through a different matrix — while text and framebuffers still
rasterize at the true device resolution, because `scale` is also pushed as the ambient
[`content_scale`](@ref).

Framebuffer-caching components inside (`Plot`, `PolarPlot`, `SmithPlot`) refresh their caches
in the one pass: `push_framebuffer!` suspends the enclosing scissor clip while their framebuffer is
bound. (A second, off-window "warm" pass used to do that refresh, drawing the whole subtree twice
per frame.)
"""
function embed_scaled_view(
    view::AbstractView,
    origin_x::Float32, origin_y::Float32,
    width_points::Float32, height_points::Float32,
    scale::Float32,
    projection_matrix::Mat4{Float32};
    cursor_position::Point2f=Point2f(0.0f0, 0.0f0),
    window_size::Size=Size(0.0f0, 0.0f0)
)
    (scale > 0 && width_points > 0 && height_points > 0) || return nothing

    transform = affine_compose(affine_translate(origin_x, origin_y), affine_scale(scale))
    with_affine_transform(projection_matrix, transform) do local_projection
        with_content_scale(scale) do
            interpret_view(view, 0.0f0, 0.0f0, width_points, height_points,
                local_projection, cursor_position, window_size)
        end
    end
    return nothing
end
