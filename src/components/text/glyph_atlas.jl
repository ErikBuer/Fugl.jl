"""
Unique identifier for a glyph at a specific size and font.
"""
struct GlyphKey
    font_hash::UInt
    char::Char
    pixelsize::Int
end

"""
UV coordinates and dimensions for a glyph in the atlas.
"""
struct GlyphUV
    u_min::Float32
    v_min::Float32
    u_max::Float32
    v_max::Float32
    width::Int
    height::Int
    bearing_x::Float32
    bearing_y::Float32
    advance::Float32
end

"""
A texture atlas that stores multiple glyphs in a single OpenGL texture.
This dramatically speeds up text rendering by avoiding texture creation per glyph.
"""
mutable struct GlyphAtlas
    # No texture until something actually renders: glyph packing and measurement are pure CPU
    # work on `atlas_data`, and both must work without an OpenGL context.
    texture::Union{GL.Texture{Float32,2},Nothing}
    width::Int
    height::Int
    current_x::Int
    current_y::Int
    row_height::Int
    glyph_cache::Dict{GlyphKey,GlyphUV}
    atlas_data::Matrix{Float32}
    pending_uploads::Vector{NTuple{4,Int}}  # (x, y, width, height) regions not yet on the GPU
    # Set when a glyph could not be packed. The atlas has no per-glyph eviction: it is a bump
    # allocator, so the only way to reclaim space is to repack it wholesale. That cannot happen
    # mid-frame — UVs already in the current batch would point at the old layout — so the frame
    # loop drains this flag between frames via `compact_glyph_atlas_if_needed!`.
    overflowed::Bool
end

"""
Empty texels kept around every glyph in the atlas, so that linear filtering at a glyph's edge
samples nothing but that glyph. One is enough at any scale: the atlas has no mipmaps, so a bilinear
sample taken inside the glyph's rectangle reads at most one texel beyond it.
"""
const GLYPH_ATLAS_PADDING = 1

# Global glyph atlas instance (now defined after the struct)
const GLYPH_ATLAS = Ref{Union{Nothing,GlyphAtlas}}(nothing)

function Base.hash(key::GlyphKey, h::UInt)
    return hash(key.font_hash, hash(key.char, hash(key.pixelsize, h)))
end

function Base.:(==)(a::GlyphKey, b::GlyphKey)
    return a.font_hash == b.font_hash && a.char == b.char && a.pixelsize == b.pixelsize
end

"""
    get_glyph_atlas() -> GlyphAtlas

Get the global glyph atlas, creating it if it doesn't exist.
"""
function get_glyph_atlas()
    if GLYPH_ATLAS[] === nothing
        GLYPH_ATLAS[] = create_glyph_atlas()
    end
    return GLYPH_ATLAS[]
end

"""
    create_glyph_atlas(width=4096, height=4096) -> GlyphAtlas

Create a new glyph atlas texture with larger size for better performance.
Inspired by Makie.jl's approach with larger atlases to reduce cache misses.
"""
function create_glyph_atlas(width::Int=4096, height::Int=4096)
    # Create empty texture data with larger default size
    atlas_data = zeros(Float32, width, height)

    texture = if gl_active()
        GL.Texture(
            atlas_data;
            minfilter=:linear,
            magfilter=:linear,
            x_repeat=:clamp_to_edge,
            y_repeat=:clamp_to_edge
        )
    else
        nothing
    end

    return GlyphAtlas(
        texture,
        width,
        height,
        1,        # current_x (start at 1 for Julia 1-based indexing)
        1,        # current_y (start at 1 for Julia 1-based indexing)
        1,        # row_height
        Dict{GlyphKey,GlyphUV}(),
        atlas_data,
        NTuple{4,Int}[],
        false     # overflowed
    )
end

"""
    ensure_atlas_texture!(atlas::GlyphAtlas)::GL.Texture{Float32,2}

Bring the atlas texture up to date with `atlas_data` and return it. Requires an active GL
backend.

Glyphs packed while no context existed are uploaded here: if the texture does not exist yet it
is created from the whole matrix in one go, otherwise only the regions recorded in
`pending_uploads` are re-sent.
"""
function ensure_atlas_texture!(atlas::GlyphAtlas)::GL.Texture{Float32,2}
    texture = atlas.texture
    if texture === nothing
        texture = GL.Texture(
            atlas.atlas_data;
            minfilter=:linear,
            magfilter=:linear,
            x_repeat=:clamp_to_edge,
            y_repeat=:clamp_to_edge
        )
        atlas.texture = texture
        empty!(atlas.pending_uploads)
        return texture
    end

    if !isempty(atlas.pending_uploads)
        GL.bind(texture)
        glFinish()
        for (x_start, y_start, region_width, region_height) in atlas.pending_uploads
            GL.texsubimage(
                texture,
                atlas.atlas_data[x_start:x_start+region_width-1, y_start:y_start+region_height-1],
                x_start:x_start+region_width-1,
                y_start:y_start+region_height-1
            )
        end
        empty!(atlas.pending_uploads)
    end

    return texture
end

"""
    get_font_hash(font::FontHandle) -> UInt

Get a unique hash for a font face.
"""
function get_font_hash(font::FontHandle)
    # Looked up for every glyph drawn, and `family_name`/`style_name` each copy a string out of the
    # FreeType face, so the hash is kept per font object. `clear_font_cache!` empties it with the
    # fonts it belongs to.
    return get!(() -> hash((font.family_name, font.style_name)), FONT_HASHES, font)
end

"""
Each loaded font's `get_font_hash`, by identity.
"""
const FONT_HASHES = IdDict{Any,UInt}()

# ── Size-independent glyph metrics ────────────────────────────────────────────
#
# A `GlyphUV`'s advance and bearings are whatever FreeType reported at the size that entry was
# rasterized at, and FreeType grid-fits them: the advance of "R" is 5px at size 8 *and* at size 9,
# then 6px at 10. Per em that is 0.625, 0.556, 0.600 — a ±7% wobble, and not even monotonic.
#
# For snapped text that is exactly right; it is the hinting that makes a 9px label crisp. For
# continuous text it is fatal, and it is not something the residual scale can undo, because the
# error is in the metric rather than in the ratio. Scaling a grid-fitted advance by `size/raster`
# reproduces the wobble at a smaller amplitude, which is still a string whose width jitters — and
# sometimes shrinks — as the zoom increases.
#
# So under `fractional_size` the layout metrics come from one rasterization per glyph at
# `REFERENCE_METRIC_SIZE`, stored per em and multiplied by the size actually wanted. Advances are
# then exactly proportional to size, quantized only by the reference (under 1%), and monotonic by
# construction. The atlas entry is still what supplies the bitmap and its UVs; only the numbers
# that drive layout come from here.

"""
Size, in pixels, at which glyph metrics are sampled for [`CONTINUOUS_TEXT`](@ref). Large enough
that grid-fitting the advance costs well under a percent, small enough to rasterize once per
glyph without noticing.
"""
const REFERENCE_METRIC_SIZE = 128

"""
Advance and bearings of one glyph, per em — multiply by a pixel size to use.
"""
struct GlyphMetrics
    advance::Float32
    bearing_x::Float32
    bearing_y::Float32
end

const GLYPH_METRICS_CACHE = Dict{Tuple{UInt,Char},GlyphMetrics}()

"""
    get_glyph_metrics(font::FontHandle, char::Char)::GlyphMetrics

Size-independent metrics for `char`, sampled once at [`REFERENCE_METRIC_SIZE`](@ref) and cached.
"""
function get_glyph_metrics(font::FontHandle, char::Char)::GlyphMetrics
    key = (get_font_hash(font), char)
    cached = get(GLYPH_METRICS_CACHE, key, nothing)
    cached === nothing || return cached

    _, extent = render_glyph(font, char, REFERENCE_METRIC_SIZE)
    inv_ref = 1.0f0 / Float32(REFERENCE_METRIC_SIZE)
    metrics = GlyphMetrics(
        Float32(extent.advance[1]) * inv_ref,
        Float32(extent.horizontal_bearing[1]) * inv_ref,
        Float32(extent.horizontal_bearing[2]) * inv_ref
    )
    GLYPH_METRICS_CACHE[key] = metrics
    return metrics
end

"""
    glyph_layout_metrics(font, char, glyph_uv, scaling) -> (advance, bearing_x, bearing_y)

The advance and bearings to lay this glyph out with, in device pixels.

Under a snapping mode these are the atlas entry's own grid-fitted values — unchanged, and the
reason snapped text is crisp. Under [`CONTINUOUS_TEXT`](@ref) they come from
[`get_glyph_metrics`](@ref) instead, so that they vary smoothly with size.
"""
@inline function glyph_layout_metrics(font::FontHandle, char::Char, glyph_uv::GlyphUV, scaling::GlyphScaling)
    if text_raster_mode().fractional_size
        metrics = get_glyph_metrics(font, char)
        size_px = scaling.size_px
        return (metrics.advance * size_px, metrics.bearing_x * size_px, metrics.bearing_y * size_px)
    end
    return (glyph_uv.advance, glyph_uv.bearing_x, glyph_uv.bearing_y)
end

"""
    overflow_glyph_uv(extent) -> GlyphUV

A zero-size entry carrying only the glyph's metrics, returned when a glyph cannot be packed.
Advances and bearings stay correct, so the rest of the string is laid out and measured as
usual — only the one character is missing, and only until the atlas is compacted.
"""
function overflow_glyph_uv(extent)
    return GlyphUV(
        0.0f0, 0.0f0, 0.0f0, 0.0f0,
        0, 0,
        Float32(extent.horizontal_bearing[1]),
        Float32(extent.horizontal_bearing[2]),
        Float32(extent.advance[1])
    )
end

"""
    compact_glyph_atlas_if_needed!()::Bool

Repack the glyph atlas if anything failed to fit since the last check, returning whether it did.

Called once per frame, between frames — never mid-render, because every `GlyphUV` handed out
during a frame is an offset into the current packing, and batches hold those offsets until they
are drawn.

The atlas is a bump allocator with no per-glyph eviction, so "compaction" is a wholesale reset:
the cache is dropped and the next frame repacks exactly the glyphs it actually uses. That costs
one frame of FreeType rasterization for the visible set, which is far cheaper than it sounds and
is self-healing — a session that zoomed through a thousand sizes returns to holding only the
handful on screen. The texture and its backing matrix are left as they are; with every UV
invalidated, stale pixels are unreachable, and clearing them would mean a pointless 64 MB upload.
"""
function compact_glyph_atlas_if_needed!()::Bool
    atlas = GLYPH_ATLAS[]
    atlas === nothing && return false
    atlas.overflowed || return false

    empty!(atlas.glyph_cache)
    empty!(atlas.pending_uploads)
    atlas.current_x = 1
    atlas.current_y = 1
    atlas.row_height = 1
    atlas.overflowed = false
    return true
end

"""
    get_or_insert_glyph!(atlas::GlyphAtlas, font, char, pixelsize) -> GlyphUV

Get glyph UV coordinates from atlas, inserting the glyph if not present.
"""
function get_or_insert_glyph!(atlas::GlyphAtlas, font::FontHandle, char::Char, pixelsize::Int)
    key = GlyphKey(get_font_hash(font), char, pixelsize)

    # Return cached glyph if it exists
    if haskey(atlas.glyph_cache, key)
        return atlas.glyph_cache[key]
    end

    # Render the glyph
    bitmap, extent = render_glyph(font, char, pixelsize)

    # Handle empty glyphs (like spaces). Nothing is written to the atlas, so the packing cursor
    # must not move — advancing it by the glyph's *text* advance, which is what this used to do,
    # burned a strip of atlas per cached space for no reason.
    if isempty(bitmap) || size(bitmap, 1) == 0 || size(bitmap, 2) == 0
        glyph_uv = GlyphUV(
            0.0f0, 0.0f0, 0.0f0, 0.0f0,  # UV coordinates (empty)
            0, 0,                        # width, height
            Float32(extent.horizontal_bearing[1]),
            Float32(extent.horizontal_bearing[2]),
            Float32(extent.advance[1])
        )

        atlas.glyph_cache[key] = glyph_uv
        return glyph_uv
    end

    # Get bitmap dimensions
    glyph_width, glyph_height = size(bitmap)

    # The glyph is packed with an empty border of `GLYPH_ATLAS_PADDING` texels around it. A
    # FreeType bitmap is cropped to its ink, so without one the texels just outside a glyph's
    # UV rectangle are the edge of its neighbour — and linear filtering reaches them whenever a
    # quad is not texel-aligned: continuously scaled canvas text, a rotation that is not a quarter
    # turn. That showed as slivers of the next letter along a glyph's edge.
    slot_width = glyph_width + 2 * GLYPH_ATLAS_PADDING
    slot_height = glyph_height + 2 * GLYPH_ATLAS_PADDING

    # A glyph wider or taller than the whole atlas can never be packed, at any occupancy —
    # repacking would not help, so report it as overflow without flagging a compaction.
    if slot_width > atlas.width || slot_height > atlas.height
        return overflow_glyph_uv(extent)
    end

    # Check if we need to move to next row
    if atlas.current_x + slot_width - 1 > atlas.width
        atlas.current_x = 1
        atlas.current_y += atlas.row_height
        atlas.row_height = slot_height  # Start new row with current glyph height
    else
        # Update row height for current row
        atlas.row_height = max(atlas.row_height, slot_height)
    end

    # Check if atlas is full.
    #
    # The result is deliberately *not* cached. Caching it — which is what this used to do — makes
    # the failure permanent and invisible: the character is bound to a zero-size quad for the rest
    # of the session, so text silently disappears rather than recovering once space is reclaimed.
    if atlas.current_y + slot_height - 1 > atlas.height
        atlas.overflowed = true
        return overflow_glyph_uv(extent)
    end

    # Insert glyph into atlas. Both dimensions are known to fit at this point, so the slot is
    # written whole and the uploaded region always matches what was written. The border is
    # written as well as the bitmap: compaction leaves the old packing's pixels in `atlas_data`,
    # so a border that is merely not written is not necessarily empty.
    slot_x = atlas.current_x
    slot_y = atlas.current_y
    slot_x_end = slot_x + slot_width - 1
    slot_y_end = slot_y + slot_height - 1
    x_start = slot_x + GLYPH_ATLAS_PADDING
    y_start = slot_y + GLYPH_ATLAS_PADDING
    x_end = x_start + glyph_width - 1
    y_end = y_start + glyph_height - 1

    atlas.atlas_data[slot_x:slot_x_end, slot_y:slot_y_end] .= 0.0f0
    atlas.atlas_data[x_start:x_end, y_start:y_end] = Float32.(bitmap) ./ 255.0f0

    # Get the glyph onto the GPU. Without a texture to upload into, record the region so
    # `ensure_atlas_texture!` can send it once a context exists.
    atlas_texture = atlas.texture
    if atlas_texture === nothing
        push!(atlas.pending_uploads, (slot_x, slot_y, slot_width, slot_height))
    else
        slot_data = atlas.atlas_data[slot_x:slot_x_end, slot_y:slot_y_end]

        GL.bind(atlas_texture)  # Ensure texture is bound
        glFinish()  # Wait for all OpenGL commands to complete

        GL.texsubimage(atlas_texture, slot_data, slot_x:slot_x_end, slot_y:slot_y_end)
    end

    # Calculate UV coordinates (normalized coordinates for OpenGL)
    u_min = Float32(x_start - 1) / Float32(atlas.width)
    v_min = Float32(y_start - 1) / Float32(atlas.height)
    u_max = Float32(x_start - 1 + glyph_width) / Float32(atlas.width)
    v_max = Float32(y_start - 1 + glyph_height) / Float32(atlas.height)

    # Create glyph UV
    glyph_uv = GlyphUV(
        u_min, v_min, u_max, v_max,
        glyph_width, glyph_height,
        Float32(extent.horizontal_bearing[1]),
        Float32(extent.horizontal_bearing[2]),
        Float32(extent.advance[1])
    )

    # Update atlas state - move to next position in current row
    atlas.current_x += slot_width
    # row_height is already updated above when placing the glyph

    # Cache the glyph
    atlas.glyph_cache[key] = glyph_uv

    return glyph_uv
end

"""
    clear_glyph_atlas!()

Clear the global glyph atlas cache and any associated batches.
"""
function clear_glyph_atlas!()
    GLYPH_ATLAS[] = nothing
    empty!(GLYPH_METRICS_CACHE)
    lock(() -> empty!(GLYPH_ADVANCE_MEMO), GLYPH_ADVANCE_LOCK)
    # Formulas are measured from the same glyphs, keyed the same way (`Formula.jl`).
    empty!(MATH_GLYPH_EXTENTS)
    empty!(FORMULA_LAYOUT_CACHE)
end