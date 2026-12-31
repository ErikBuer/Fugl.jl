"""
    svg_font_attributes(font::FontHandle)::String

The `font-family`, `font-weight` and `font-style` for a face.

The family is emitted with a generic fallback appended, for a document that does not embed the
face (see [`embedded_font_faces`](@ref)) read where it is not installed. Weight and style are recovered from the face's style
name, which is where FreeType keeps them — a "Bold Italic" face is one face, not a family plus
two attributes, so they have to be projected back out for SVG.
"""
function svg_font_attributes(font::FontHandle)::String
    family = font.family_name
    style = lowercase(font.style_name)

    fallback = occursin("mono", lowercase(family)) ? "monospace" :
               occursin("serif", lowercase(family)) && !occursin("sans", lowercase(family)) ? "serif" :
               "sans-serif"

    attributes = string("font-family=\"", xml_escape(family), ", ", fallback, "\"")
    occursin("bold", style) && (attributes *= " font-weight=\"bold\"")
    (occursin("italic", style) || occursin("oblique", style)) && (attributes *= " font-style=\"italic\"")
    return attributes
end

"""
    record_characters!(doc, font, text)

Note the characters of `text` as drawn in `font`, for the subset of it the document embeds.
"""
function record_characters!(doc::SVGDocument, font::FontHandle, text::AbstractString)
    _, characters = get!(doc.fonts, string(font.family_name, "|", font.style_name)) do
        (font, Dict{Char,Int}())
    end
    for character in text
        get!(() -> font_glyph_index(font, character), characters, character)
    end
    return nothing
end

"""
    embedded_font_faces(doc)::String

An `@font-face` rule per face the document drew text in, each carrying a subset of the face — the
glyphs of the characters drawn in it — as a base64 WOFF. Its family, weight and style are the ones
[`svg_font_attributes`](@ref) writes on the text, so the text finds it. A face with no file behind
it (the stub face) is left to the reader's fallback.
"""
function embedded_font_faces(doc::SVGDocument)::String
    rules = String[]
    for key in sort!(collect(keys(doc.fonts)))
        font, characters = doc.fonts[key]
        whole_file = font_file_bytes(font)
        whole_file === nothing && continue
        subset = subset_truetype(whole_file, values(characters); characters=characters)
        style = lowercase(font.style_name)
        push!(rules, string(
            "@font-face { font-family: '", replace(font.family_name, "'" => ""), "'; ",
            "font-weight: ", occursin("bold", style) ? "bold" : "normal", "; ",
            "font-style: ", occursin("italic", style) || occursin("oblique", style) ? "italic" : "normal", "; ",
            "src: url('data:font/woff;base64,", base64_text(woff_file(subset)), "') format('woff'); }"))
    end
    return join(rules, "\n")
end

"""
    glyph_definition!(doc, font, character)::Union{SVGGlyph,Nothing}

The outline of `character` in `font`, written into the document's `<defs>` the first time it is
drawn; `nothing` for a face without outlines (the stub face, a bitmap font).
"""
function glyph_definition!(doc::SVGDocument, font::Abstraction.FTFont, character::Char)::Union{SVGGlyph,Nothing}
    return get!(doc.glyphs, (font, font_glyph_index(font, character))) do
        outline = SVG.svg_glyph_path_data(font, character)
        outline === nothing && return nothing
        path_data, units = outline
        isempty(path_data) && return SVGGlyph("", units)
        id = next_id!(doc, "glyph")
        print(doc.defs, string("<path id=\"", id, "\" d=\"", path_data, "\"/>\n"))
        return SVGGlyph(id, units)
    end
end

glyph_definition!(::SVGDocument, ::StubFont, ::Char)::Union{SVGGlyph,Nothing} = nothing

"""
    emit_outlined_text(doc, font, text, positions, y, size_points, color, clip_attribute)::Bool

Emit one line of text as a `<use>` of each glyph's outline at its place in `positions`, or emit
nothing and return false when a glyph has no outline, so the caller writes the line as text.

The run's group carries the scale from font units to points, so the glyphs inside it are placed in
whole font units — as fine as the outlines themselves are drawn. The clip goes on a group outside
that one, since a clip path is read in the coordinates of the element it is on.
"""
function emit_outlined_text(doc::SVGDocument, font::FontHandle, text::AbstractString,
    positions::Vector{Float32}, y::Float32, size_points::Real, color::Vec4{Float32},
    clip_attribute::AbstractString)::Bool

    uses = IOBuffer()
    scale = 0.0
    for (position, character) in zip(positions, text)
        glyph = glyph_definition!(doc, font, character)
        glyph === nothing && return false
        isempty(glyph.id) && continue
        scale = size_points / glyph.units
        offset = round(Int, (position - positions[1]) / scale)
        print(uses, "<use xlink:href=\"#", glyph.id, "\"", offset == 0 ? "" : string(" x=\"", offset, "\""), "/>")
    end
    scale > 0 || return true  # Only spaces.

    # Not `svg_number`: three decimals of a scale around 0.01 would be off by several percent.
    group = string("<g transform=\"translate(", svg_number(positions[1]), " ", svg_number(y),
        ") scale(", string(round(Float64(scale); sigdigits=7)), ")\" ", paint_attributes("fill", color), ">",
        String(take!(uses)), "</g>")
    emit!(doc, isempty(clip_attribute) ? string(group, "\n") : string("<g", clip_attribute, ">", group, "</g>\n"))
    return true
end

"""
Emit one line of text as a `<text>` element, or as glyph outlines when the document asks for them.

`y` is the baseline, which is also SVG's default text anchor, so it passes through unchanged.

# Why the run is anchored and measured rather than positioned glyph by glyph

Fugl knows where every glyph belongs, and SVG's `x` attribute accepts a list of positions to say
so. That is valid SVG 1.1 — and browsers honour it — but partial renderers do not: MuPDF ignores a
multi-value `x` entirely and falls back to zero, which piles every label in the document against
its left edge. An export that only survives in a browser is not much of an export.

So the run is anchored at its first glyph and its total width pinned with `textLength`, which is
far more widely implemented. With the font embedded the natural width already matches, so nothing
is stretched; if a reader substitutes a face, the run still starts in the right place and is held
to the right width instead of drifting across the geometry drawn around it. A reader that supports
neither still gets text at the correct origin.

`clip_bounds_points` is honoured by clipping the element rather than by trimming glyph quads the
way the raster path does — SVG clips paths, so partial characters come out correctly without any
per-glyph work.
"""
function emit_text(doc::SVGDocument, font::FontHandle, text::AbstractString,
    x::Float32, y::Float32, size_points::Real, color::Vec4{Float32},
    clip_bounds_points::Union{Rectangle,Nothing})

    isempty(text) && return nothing
    color[4] <= 0.0f0 && return nothing

    positions, run_width = glyph_layout(font, text, x, size_points)
    isempty(positions) && return nothing

    clip_attribute = ""
    if clip_bounds_points !== nothing
        clip_id = next_id!(doc, "clip")
        bounds = clip_bounds_points
        print(doc.defs, string("<clipPath id=\"", clip_id, "\"><rect x=\"", svg_number(bounds.x),
            "\" y=\"", svg_number(bounds.y), "\" width=\"", svg_number(bounds.width),
            "\" height=\"", svg_number(bounds.height), "\"/></clipPath>\n"))
        clip_attribute = string(" clip-path=\"url(#", clip_id, ")\"")
    end

    doc.text_as_outlines &&
        emit_outlined_text(doc, font, text, positions, y, size_points, color, clip_attribute) && return nothing
    doc.embed_fonts && record_characters!(doc, font, text)

    # `textLength` on a single character does nothing (there is no inter-glyph space to adjust) and
    # some renderers dislike a zero width, so it is only emitted where it can mean something.
    length_attribute = length(positions) > 1 && run_width > 0.0f0 ?
                       string(" textLength=\"", svg_number(run_width), "\" lengthAdjust=\"spacing\"") : ""

    emit!(doc, string(
        "<text x=\"", svg_number(positions[1]),
        "\" y=\"", svg_number(y),
        "\" ", svg_font_attributes(font),
        " font-size=\"", svg_number(Float32(size_points)), "\" ",
        paint_attributes("fill", color),
        " xml:space=\"preserve\"", length_attribute, clip_attribute, ">",
        xml_escape(text), "</text>\n"))
    return nothing
end

function draw_text(backend::SVGBackend, font_face::FontHandle, text::AbstractString,
    x::Float32, y::Float32, size_points::Real, ::Mat4{Float32}, color::Vec4{Float32};
    clip_bounds_points::Union{Rectangle,Nothing}=nothing)

    emit_text(backend.document, font_face, text, x, y, size_points, color, clip_bounds_points)
    return get_global_text_batch()
end

function draw_multiline_text_batched(backend::SVGBackend, font_face::FontHandle,
    lines::AbstractVector{<:AbstractString}, x_positions::AbstractVector{Float32}, y_positions::AbstractVector{Float32},
    size_points::Real, ::Mat4{Float32}, color::Vec4{Float32}, batch::GlyphBatch=get_global_text_batch();
    clip_bounds_points::Union{Rectangle,Nothing}=nothing)

    doc = backend.document
    for (line_index, line) in enumerate(lines)
        (line_index > length(x_positions) || line_index > length(y_positions)) && break
        emit_text(doc, font_face, line, x_positions[line_index], y_positions[line_index],
            size_points, color, clip_bounds_points)
    end
    return batch
end
