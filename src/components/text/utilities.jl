function create_text_texture(mat::Matrix{Float32})::GL.Texture
    # Create a GL.Texture
    texture = GL.Texture(mat;
        minfilter=:linear,
        magfilter=:linear,
        x_repeat=:clamp_to_edge,
        y_repeat=:clamp_to_edge
    )

    return texture
end

"""
    measure_word_width_cached(font::FontHandle, word::AbstractString, size_points::Real)::Float32

Measure the width of a word using cached glyph advance widths from the glyph atlas.
This is faster than measure_word_width since it avoids re-rendering glyphs that are already cached.
"""
function measure_word_width_cached(font::FontHandle, word::AbstractString, size_points::Real)::Float32
    atlas = get_glyph_atlas()
    width = 0.0f0

    # Device pixels per layout point, including any ambient content scale (see `render_scale.jl`)
    # — an embedded subtree drawn at its own zoom rasterizes, and therefore measures, at the
    # resolution it is actually drawn at rather than the window's.
    total_scale = render_scale()

    # Resolve the size the same way the draw path does — same atlas entry, same residual scale.
    # Measuring through a different rule is how layout starts drifting against the glyphs.
    scaling = resolve_glyph_scaling(size_points)
    inv_total_scale = 1.0f0 / total_scale

    for char in word
        glyph_uv = get_or_insert_glyph!(atlas, font, char, scaling.pixelsize)
        advance, _, _ = glyph_layout_metrics(font, char, glyph_uv, scaling)
        # Convert advance from pixel coordinates back to effective coordinates
        width += advance * inv_total_scale
    end

    return width
end

"""
    measure_word_width(font::FontHandle, word::AbstractString, size_points::Real)::Float32

Measure the width of a word using FreeType for accurate rendering metrics.
"""
function measure_word_width(font::FontHandle, word::AbstractString, size_points::Real)::Float32
    width = 0.0f0
    pixelsize = max(1, round(Int, size_points))
    font_hash = get_font_hash(font)
    for char in word
        width += glyph_advance(font, font_hash, char, pixelsize)
    end
    return width
end

"""
Advances by (font, pixel size, glyph), for `measure_word_width`. Bounded by the glyphs a session
actually draws — unlike a memo by word, which would grow with every distinct string — and cleared
with the glyph atlas (`clear_glyph_atlas!`), so nothing measured during precompilation is
serialized into an image.
"""
const GLYPH_ADVANCE_MEMO = Dict{Tuple{UInt64,Int,Char},Float32}()
const GLYPH_ADVANCE_LOCK = ReentrantLock()

"""
A glyph's advance at `pixelsize`, rendered through FreeType once and remembered. Measuring by
rendering every glyph every time made a text editor redraw cost a FreeType rasterization per
character on screen — the whole cost of scrolling a long text.
"""
function glyph_advance(font::FontHandle, font_hash::UInt64, char::Char, pixelsize::Int)::Float32
    key = (font_hash, pixelsize, char)
    cached = lock(() -> get(GLYPH_ADVANCE_MEMO, key, nothing), GLYPH_ADVANCE_LOCK)
    cached === nothing || return cached
    _, extent = render_glyph(font, char, pixelsize)
    advance = Float32(extent.advance[1])
    lock(() -> GLYPH_ADVANCE_MEMO[key] = advance, GLYPH_ADVANCE_LOCK)
    return advance
end

# Memo for `measure_word_width_memoized`, keyed by (font, pixel size, word).
const WORD_WIDTH_MEMO = Dict{Tuple{UInt64,Int,String},Float32}()

"""
    measure_word_width_memoized(font::FontHandle, word::AbstractString, size_points::Real)::Float32

`measure_word_width` with the result remembered per (font, size, word).

Same metrics as `measure_word_width` — this is a pure memo over it, not a different measurement
— but it rasterizes each glyph only the first time. Unlike `measure_word_width_cached` it needs
neither a glyph atlas nor an active DPI scaling, so it is safe wherever plain FreeType is, and
in particular at view *construction* time rather than only during layout.

Use it for short, repeating, layout-fixed strings that a component measures every frame it
exists (labels on pills, tabs, buttons). Do not use it for arbitrary user text — an editor's
buffer would put a new entry in the memo on every keystroke.
"""
function measure_word_width_memoized(font::FontHandle, word::AbstractString, size_points::Real)::Float32
    pixelsize = max(1, round(Int, size_points))
    key = (get_font_hash(font), pixelsize, String(word))
    cached = get(WORD_WIDTH_MEMO, key, nothing)
    cached === nothing || return cached

    width = measure_word_width(font, word, size_points)
    WORD_WIDTH_MEMO[key] = width
    return width
end

function calculate_horizontal_offset(container_width::Real, text_width::Real, align::Symbol)::Float32
    if align == :left
        return 0.0f0
    elseif align == :center
        return (container_width - text_width) / 2.0f0
    elseif align == :right
        return container_width - text_width
    else
        error("Unsupported horizontal alignment: $align")
    end
end

function calculate_text_vertical_offset(container_height::Real, total_text_height::Real, line_height::Real, align::Symbol)::Float32
    if align == :top
        # For top alignment, start from the top (baseline of first line)
        return line_height
    elseif align == :middle
        # For middle alignment, center the entire text block in the container
        # The total_text_height represents the height of all lines combined
        # We want the center of the text block to be at the center of the container
        return (container_height - total_text_height) / 2.0f0 + line_height
    elseif align == :bottom
        # For bottom alignment, position so the last line is at the bottom
        return container_height - total_text_height + line_height
    else
        error("Unsupported vertical alignment: $align")
    end
end