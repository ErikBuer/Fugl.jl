"""
    TextRasterMode(snap_positions, fractional_size)

How glyphs are sized and placed for the subtree currently being rendered. See
[`PIXEL_SNAPPED_TEXT`](@ref) and [`CONTINUOUS_TEXT`](@ref) for the two useful values, and
[`with_text_raster_mode`](@ref) for how to select one.
"""
struct TextRasterMode
    snap_positions::Bool
    fractional_size::Bool
end

"""
Glyphs rasterized at whole pixel sizes and placed on whole pixel boundaries: maximum crispness,
at the cost of size and position quantizing as the scale changes. The default, and what all
ordinary UI chrome should use.
"""
const PIXEL_SNAPPED_TEXT = TextRasterMode(true, false)

"""
Glyphs sized and placed continuously, so text scales and moves smoothly under a zoom. Slightly
softer than [`PIXEL_SNAPPED_TEXT`](@ref) because the glyph bitmap is resampled; use it for
zoomable document content, not for UI chrome.
"""
const CONTINUOUS_TEXT = TextRasterMode(false, true)

const TEXT_RASTER_MODE_STACK = TextRasterMode[]
const CURRENT_TEXT_RASTER_MODE = Ref{TextRasterMode}(PIXEL_SNAPPED_TEXT)

"""
    text_raster_mode()::TextRasterMode

The rasterization mode in force for the subtree currently being rendered.
[`PIXEL_SNAPPED_TEXT`](@ref) outside a [`with_text_raster_mode`](@ref) block.
"""
@inline text_raster_mode()::TextRasterMode = CURRENT_TEXT_RASTER_MODE[]

"""
    push_text_raster_mode!(mode::TextRasterMode)

Make `mode` current for the subtree about to be rendered. Prefer
[`with_text_raster_mode`](@ref), which cannot leak a push.
"""
function push_text_raster_mode!(mode::TextRasterMode)
    push!(TEXT_RASTER_MODE_STACK, CURRENT_TEXT_RASTER_MODE[])
    CURRENT_TEXT_RASTER_MODE[] = mode
    return nothing
end

"""
    pop_text_raster_mode!()

Restore the mode saved by the matching [`push_text_raster_mode!`](@ref).
"""
function pop_text_raster_mode!()
    if isempty(TEXT_RASTER_MODE_STACK)
        log_warning("Attempting to pop from empty text raster mode stack")
        CURRENT_TEXT_RASTER_MODE[] = PIXEL_SNAPPED_TEXT
        return nothing
    end
    CURRENT_TEXT_RASTER_MODE[] = pop!(TEXT_RASTER_MODE_STACK)
    return nothing
end

"""
    with_text_raster_mode(f, mode::TextRasterMode)

Run `f` with `mode` as the ambient text rasterization mode, restoring the previous one
afterwards even if `f` throws.

```julia
with_text_raster_mode(Fugl.CONTINUOUS_TEXT) do
    draw_canvas_elements(...)
end
```
"""
function with_text_raster_mode(f::F, mode::TextRasterMode) where {F}
    push_text_raster_mode!(mode)
    try
        f()
    finally
        pop_text_raster_mode!()
    end
end

"""
    reset_text_raster_mode!()

Drop any pushed mode. Called when a frame is torn down mid-render (see `reset_all_caches!`) so a
throw inside a canvas cannot leave the rest of the UI rendering unsnapped.
"""
function reset_text_raster_mode!()
    empty!(TEXT_RASTER_MODE_STACK)
    CURRENT_TEXT_RASTER_MODE[] = PIXEL_SNAPPED_TEXT
    return nothing
end

# ── The rasterization size ladder ─────────────────────────────────────────────
#
# Under `fractional_size`, the requested size is almost never a whole number of pixels, but the
# atlas can only hold whole-pixel rasterizations, one cache entry per (font, char, size). Which
# sizes we allow is therefore a direct trade between fidelity and atlas pressure, and a zoomable
# canvas leans hard on the atlas: sweeping the wheel across a decade of zoom asks for *every*
# size in between.
#
# Three regimes:
#
#   size <= SMALL_RASTER_SIZE_LIMIT   supersampled: rasterized at `SMALL_RASTER_SUPERSAMPLE`
#                                     times the requested size, rounded up to a whole pixel, and
#                                     minified back down. Two things follow from the 2x. The
#                                     rounding-up error is halved, because the grid of available
#                                     sizes is twice as fine — plain integer sizes would cost up
#                                     to 20% of minification down here, where a fifth of a pixel
#                                     of blur is the difference between legible and mush. And
#                                     what is left is minification of a master with *more*
#                                     detail than the target, which is the well-conditioned
#                                     direction for a resample. It is nearly free: the whole
#                                     band, 63 rasterizations per character, is about 40k atlas
#                                     pixels — a quarter of a percent of the atlas.
#
#   size <= MAX_RASTER_SIZE           a geometric ladder, RASTER_LADDER_RUNGS rungs per octave,
#                                     rounding up. Minification stays within `2^(-1/8) ≈ 0.917`,
#                                     invisible at these sizes, and three octaves cost 24 entries
#                                     per character instead of 224 integer sizes. Supersampling
#                                     is not worth its area here — a 64px master is already well
#                                     over the detail a 60px glyph can show.
#
#   size > MAX_RASTER_SIZE            clamp the rasterization to the cap and *magnify* the quad
#                                     (scale > 1). Above a couple of hundred pixels a glyph
#                                     covers so many pixels that bilinear magnification of a
#                                     256px master reads as a smooth edge rather than a blurry
#                                     one, and it bounds what a deep zoom can do to the atlas —
#                                     without a cap, one character at 2000px is a sixth of it.

"""
Largest glyph size, in device pixels, that is rasterized supersampled under
[`CONTINUOUS_TEXT`](@ref) rather than off the geometric ladder.
"""
const SMALL_RASTER_SIZE_LIMIT = Ref{Int}(32)

"""
Oversampling factor applied below [`SMALL_RASTER_SIZE_LIMIT`](@ref): how many atlas pixels are
rasterized per device pixel of drawn glyph.
"""
const SMALL_RASTER_SUPERSAMPLE = Ref{Int}(2)

"""
Largest size, in device pixels, that is ever rasterized. Beyond this the cap's bitmap is
magnified instead, which is what keeps a deep canvas zoom from exhausting the glyph atlas.
"""
const MAX_RASTER_SIZE = Ref{Int}(256)

"""
Rasterization sizes per doubling, above [`SMALL_RASTER_SIZE_LIMIT`](@ref). Eight rungs bound the
minification at `2^(-1/8) ≈ 0.917`.
"""
const RASTER_LADDER_RUNGS = Ref{Int}(8)

"""
    GlyphScaling(pixelsize, scale, size_px)

The size an atlas entry is rasterized at, the factor its bitmap must be scaled by to reach the
size actually asked for, and that size itself in device pixels (`pixelsize * scale`).

`scale` is exactly `1.0f0` under [`PIXEL_SNAPPED_TEXT`](@ref), where the rasterization *is* the
requested size. `size_px` is what size-independent metrics are multiplied by — see
[`glyph_layout_metrics`](@ref).
"""
struct GlyphScaling
    pixelsize::Int
    scale::Float32
    size_px::Float32
end

"""
    resolve_glyph_scaling(size_points::Real)::GlyphScaling

Resolve a layout-space text size to an atlas rasterization size plus a residual scale, honouring
the ambient [`text_raster_mode`](@ref) and [`render_scale`](@ref).

Every site that measures or draws text must go through this, or measured widths and drawn widths
will disagree and layout will drift against the glyphs.
"""
@inline function resolve_glyph_scaling(size_points::Real)::GlyphScaling
    return resolve_glyph_scaling_px(Float32(size_points) * render_scale())
end

"""
    resolve_glyph_scaling_px(desired_px::Float32)::GlyphScaling

[`resolve_glyph_scaling`](@ref) for a size already expressed in device pixels.
"""
function resolve_glyph_scaling_px(desired_px::Float32)::GlyphScaling
    if !text_raster_mode().fractional_size
        # The historical path, preserved exactly: round to the nearest whole size and use the
        # bitmap at its native scale.
        pixelsize = max(1, round(Int, desired_px))
        return GlyphScaling(pixelsize, 1.0f0, Float32(pixelsize))
    end

    desired = max(1.0f0, desired_px)
    limit = SMALL_RASTER_SIZE_LIMIT[]
    cap = MAX_RASTER_SIZE[]

    raster = if desired <= Float32(limit)
        # `- eps_margin` keeps float noise on an exact size (16.000001) from costing a whole
        # extra atlas entry one step up.
        ceil(Int, desired * Float32(SMALL_RASTER_SUPERSAMPLE[]) - 1.0f-3)
    else
        rungs = RASTER_LADDER_RUNGS[]
        rung = ceil(Int, rungs * log2(desired / Float32(limit)) - 1.0f-3)
        round(Int, Float32(limit) * exp2(Float32(rung) / Float32(rungs)))
    end

    raster = clamp(raster, 1, cap)
    return GlyphScaling(raster, desired / Float32(raster), desired)
end

"""
    snap_text_position(value::Float32)::Float32

Round a device-pixel coordinate onto the pixel grid, or leave it alone when the ambient mode
places text continuously.
"""
@inline snap_text_position(value::Float32)::Float32 =
    text_raster_mode().snap_positions ? Float32(round(value)) : value

"""
    scale_metric(value::Float32, glyph_scale::Float32)::Float32

Apply a [`GlyphScaling`](@ref) residual scale to a horizontal metric (currently kerning), rounding
to a whole pixel under a snapping mode. `glyph_scale` is `1.0f0` there, so this reduces to the
`round` the snapped path has always done.
"""
@inline scale_metric(value::Float32, glyph_scale::Float32)::Float32 =
    text_raster_mode().snap_positions ? Float32(round(value * glyph_scale)) : value * glyph_scale
