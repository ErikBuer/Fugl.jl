"""
    font_resource!(doc, font)::PDFFontResource

The resource for `font` in this document, embedding it on first use.

Object numbers are reserved rather than written: the widths and the character map depend on which
glyphs the document ends up using, which is not known until it is finished.
"""
function font_resource!(doc::PDFDocument, font::FontHandle)::PDFFontResource
    key = string(font.family_name, "|", font.style_name)
    return get!(doc.fonts, key) do
        PDFFontResource(
            string("F", length(doc.fonts) + 1),
            reserve_object!(doc),
            font,
            font_units_per_em(font),
            Dict{Char,Int}()
        )
    end
end

"""
    font_units_per_em(font)::Float32

The font's design grid. PDF states glyph widths in thousandths of the text size, so every advance
read out of the face is scaled by `1000 / units_per_em`.

A [`StubFont`](@ref) has no face to ask; its synthesized metrics are already a fraction of the
pixel size, so a grid of 1000 makes the conversion the identity.
"""
font_units_per_em(font::Abstraction.FTFont)::Float32 =
    Float32(max(1, Abstraction.face_field(font, Val(:units_per_EM))))
font_units_per_em(::StubFont)::Float32 = 1000.0f0

"""
    glyph_id!(resource, character)::Int

The glyph index for a character, remembering it so the font's widths and character map can be
written for exactly the glyphs used.

Characters the font has no glyph for map to index 0 — the `.notdef` glyph — which is what a reader
will show as a blank or a box, rather than nothing at all.
"""
function glyph_id!(resource::PDFFontResource, character::Char)::Int
    return get!(resource.glyph_ids, character) do
        font_glyph_index(resource.font, character)
    end
end

"""
    glyph_advance(resource, character)::Float32

The character's advance in thousandths of the text size, as PDF's widths array wants it.

Read from the face unscaled — in font design units — rather than from a rasterized glyph, so the
number does not depend on what pixel size happened to be rendered last.
"""
function glyph_advance(resource::PDFFontResource, character::Char)::Float32
    return glyph_advance(resource.font, resource, character)
end

function glyph_advance(font::Abstraction.FTFont, resource::PDFFontResource, character::Char)::Float32
    index = glyph_id!(resource, character)

    # `FT_LOAD_NO_SCALE` leaves the metrics in design units, so the answer does not depend on
    # whatever pixel size the face was last set to for rasterizing.
    error_code = @lock getfield(font, :lock) FreeType.FT_Load_Glyph(
        font, FreeType.FT_UInt(index), FreeType.FT_LOAD_NO_SCALE)
    error_code == 0 || return 0.0f0

    metrics = Abstraction.glyph_field(font, Val(:metrics))
    return Float32(metrics.horiAdvance) * 1000.0f0 / resource.units_per_em
end

glyph_advance(::StubFont, ::PDFFontResource, ::Char)::Float32 = 600.0f0

"""
    write_font_objects!(doc, resource)

Write out everything describing an embedded font, once the document knows which glyphs it used.

Called at serialization time, not at first use: the widths array and the ToUnicode map both
enumerate the glyphs that were actually drawn.
"""
function write_font_objects!(doc::PDFDocument, resource::PDFFontResource)
    font = resource.font
    base_name = pdf_font_base_name(font)
    # Only the glyphs drawn, keeping their numbers, so the content stream's indices still hold.
    whole_file = font_file_bytes(font)
    file_bytes = whole_file === nothing ? nothing :
                 subset_truetype(whole_file, values(resource.glyph_ids))

    descendant = reserve_object!(doc)
    to_unicode = stream_object!(doc, to_unicode_cmap(resource))

    set_object!(doc, resource.font_object, string(
        "<< /Type /Font /Subtype /Type0 /BaseFont /", base_name,
        " /Encoding /Identity-H /DescendantFonts [", descendant, " 0 R]",
        " /ToUnicode ", to_unicode, " 0 R >>"))

    descriptor = reserve_object!(doc)
    set_object!(doc, descendant, string(
        "<< /Type /Font /Subtype /CIDFontType2 /BaseFont /", base_name,
        " /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >>",
        " /FontDescriptor ", descriptor, " 0 R /DW 1000 /W ", glyph_widths_array(resource),
        " /CIDToGIDMap /Identity >>"))

    # A font with no file behind it (the stub face) still needs a descriptor, but must not claim a
    # `/FontFile2` it cannot supply — a reader would reject the whole document.
    font_file_entry = ""
    if file_bytes !== nothing
        font_file = stream_object!(doc, file_bytes;
            extra_entries=string(" /Length1 ", length(file_bytes)))
        font_file_entry = string(" /FontFile2 ", font_file, " 0 R")
    end

    set_object!(doc, descriptor, string(
        "<< /Type /FontDescriptor /FontName /", base_name,
        " /Flags 4 /FontBBox [-1000 -1000 2000 2000] /ItalicAngle 0",
        " /Ascent 900 /Descent -200 /CapHeight 700 /StemV 80",
        font_file_entry, " >>"))
    return nothing
end

"""
    pdf_font_base_name(font)::String

A PDF name for the face. Spaces are not allowed in a name token, and the family and style are
joined the way a font's PostScript name conventionally is.
"""
function pdf_font_base_name(font::FontHandle)::String
    combined = string(font.family_name, "-", font.style_name)
    cleaned = replace(combined, r"[^A-Za-z0-9\-]" => "")
    return isempty(cleaned) ? "EmbeddedFont" : cleaned
end

"""
    glyph_widths_array(resource)::String

The `/W` array giving each used glyph's advance.

Every glyph is listed individually (`[gid [width] gid [width] ...]`) rather than in runs. The
export positions each glyph itself, so these widths never move anything on the page — they are
what a reader uses to work out word boundaries when someone selects the text.
"""
function glyph_widths_array(resource::PDFFontResource)::String
    isempty(resource.glyph_ids) && return "[]"

    entries = String[]
    for character in sort!(collect(keys(resource.glyph_ids)))
        index = resource.glyph_ids[character]
        index == 0 && continue
        push!(entries, string(index, " [", pdf_number(glyph_advance(resource, character)), "]"))
    end
    return string("[", join(entries, " "), "]")
end

"""
    to_unicode_cmap(resource)::Vector{UInt8}

The CMap mapping this font's glyph indices back to the characters they came from.

Identity-H addresses glyphs by index, so without this a reader holds a string of numbers: the text
looks right and copies out as mojibake, and searching finds nothing. Characters outside the basic
plane are written as a UTF-16 surrogate pair, which is the encoding the CMap's `bfchar` values use.
"""
function to_unicode_cmap(resource::PDFFontResource)::Vector{UInt8}
    mappings = String[]
    for character in sort!(collect(keys(resource.glyph_ids)))
        index = resource.glyph_ids[character]
        index == 0 && continue
        push!(mappings, string("<", uppercase(string(index, base=16, pad=4)), "> <",
            utf16_hex(character), ">"))
    end

    body = IOBuffer()
    print(body, """
/CIDInit /ProcSet findresource begin
12 dict begin
begincmap
/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def
/CMapName /Adobe-Identity-UCS def
/CMapType 2 def
1 begincodespacerange
<0000> <FFFF>
endcodespacerange
""")

    # `bfchar` sections are capped at 100 entries by the specification.
    for chunk in Iterators.partition(mappings, 100)
        entries = collect(chunk)
        print(body, length(entries), " beginbfchar\n")
        for entry in entries
            print(body, entry, "\n")
        end
        print(body, "endbfchar\n")
    end

    print(body, """
endcmap
CMapName currentdict /CMap defineresource pop
end
end
""")
    return take!(body)
end

"""
    utf16_hex(character)::String

A character as big-endian UTF-16 hex digits — one unit below U+10000, a surrogate pair above.
"""
function utf16_hex(character::Char)::String
    code = UInt32(character)
    if code < 0x10000
        return uppercase(string(code, base=16, pad=4))
    end
    adjusted = code - 0x10000
    high = 0xD800 + (adjusted >> 10)
    low = 0xDC00 + (adjusted & 0x3FF)
    return uppercase(string(high, base=16, pad=4) * string(low, base=16, pad=4))
end
