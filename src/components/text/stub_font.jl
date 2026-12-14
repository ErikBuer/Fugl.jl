"""
A stand-in for a real font face, used when FreeType must not be called.

JuliaC generates its static image without running module `__init__`s, so FreeType's native
library is uninitialized during image generation and any call into it takes the compiler down
with it. Swapping in this font (via [`freetype_active`](@ref)) lets every text code path —
measurement, atlas packing, batching, clipping — run and be compiled, using synthesized metrics.

Metrics are deliberately non-degenerate: glyphs have real width and height, so the same branches
execute as with a real face. Only the numbers differ, never the types.
"""
struct StubFont
    family_name::String
    style_name::String
end

"""
The one [`StubFont`](@ref) instance — what every font lookup answers with while
[`freetype_active`](@ref) is false. A single value rather than one per lookup, so a comparison
against it is an identity check and nothing has to decide what "the" stub face is.
"""
const STUB_FONT = StubFont("FuglStubFont", "Regular")

"""
Anything that can be measured and rendered as text. Either a real FreeType face or [`StubFont`](@ref).
"""
const FontHandle = Union{Abstraction.FTFont,StubFont}

"""
Glyph metrics in the shape `FreeType.Abstraction.renderface` returns, synthesized for [`StubFont`](@ref).
"""
struct StubGlyphExtent
    horizontal_bearing::NTuple{2,Float32}
    advance::NTuple{2,Float32}
end

"""
    render_glyph(font, character, pixelsize) -> (bitmap, extent)

Rasterize one glyph and report its metrics. The seam between Fugl and FreeType: every glyph
rasterization goes through here so it can be satisfied without the native library.
"""
render_glyph(font::Abstraction.FTFont, character::Char, pixelsize::Int) =
    Abstraction.renderface(font, character, pixelsize)

function render_glyph(::StubFont, character::Char, pixelsize::Int)
    if character == ' ' || character == '\t'
        return (zeros(UInt8, 0, 0), StubGlyphExtent((0.0f0, 0.0f0), (0.6f0 * pixelsize, 0.0f0)))
    end
    glyph_width = max(1, round(Int, 0.6f0 * pixelsize))
    glyph_height = max(1, round(Int, 0.75f0 * pixelsize))
    return (fill(0xff, glyph_width, glyph_height),
        StubGlyphExtent((0.0f0, Float32(glyph_height)), (Float32(glyph_width), 0.0f0)))
end

"""
    font_kerning(previous_character, character, font) -> (x, y)

Kerning between two characters. [`StubFont`](@ref) is unkerned.
"""
font_kerning(previous_character::Char, character::Char, font::Abstraction.FTFont) =
    Abstraction.kerning(previous_character, character, font)

font_kerning(::Char, ::Char, ::StubFont) = (0.0f0, 0.0f0)
