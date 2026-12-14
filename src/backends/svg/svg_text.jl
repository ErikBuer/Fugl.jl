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
            "src: url('data:font/woff;base64,", base64encode(woff_file(subset)), "') format('woff'); }"))
    end
    return join(rules, "\n")
end

"""
Emit one line of text as a `<text>` element.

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
    doc.embed_fonts && record_characters!(doc, font, text)

    clip_attribute = ""
    if clip_bounds_points !== nothing
        clip_id = next_id!(doc, "clip")
        bounds = clip_bounds_points
        print(doc.defs, string("<clipPath id=\"", clip_id, "\"><rect x=\"", svg_number(bounds.x),
            "\" y=\"", svg_number(bounds.y), "\" width=\"", svg_number(bounds.width),
            "\" height=\"", svg_number(bounds.height), "\"/></clipPath>\n"))
        clip_attribute = string(" clip-path=\"url(#", clip_id, ")\"")
    end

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
    lines::Vector{String}, x_positions::Vector{Float32}, y_positions::Vector{Float32},
    size_points::Real, ::Mat4{Float32}, color::Vec4{Float32}, batch::GlyphBatch=GlyphBatch();
    clip_bounds_points::Union{Rectangle,Nothing}=nothing)

    doc = backend.document
    for (line_index, line) in enumerate(lines)
        (line_index > length(x_positions) || line_index > length(y_positions)) && break
        emit_text(doc, font_face, line, x_positions[line_index], y_positions[line_index],
            size_points, color, clip_bounds_points)
    end
    return batch
end
