"""
Emit one line of text.

Each glyph gets its own text matrix rather than being run together and left to PDF's own advances.
That is deliberate: the positions come from Fugl's layout (see [`glyph_x_positions`](@ref)), so a
label lands exactly where the geometry drawn around it expects, and any disagreement between the
font's advances and Fugl's cannot accumulate along the string.

The matrix carries a `-1` in its `d` slot to undo the page's flip: the content stream is set up so
Fugl's downward y works throughout, which would otherwise leave every glyph mirrored.

`clip_bounds_points` is honoured by clipping rather than by trimming glyph quads the way the raster
path does — PDF clips paths, so partial characters come out right without any per-glyph work.
"""
function emit_text(doc::PDFDocument, font::FontHandle, text::AbstractString,
    x::Float32, y::Float32, size_points::Real, color::Vec4{Float32},
    clip_bounds_points::Union{Rectangle,Nothing})

    isempty(text) && return nothing
    color[4] <= 0.0f0 && return nothing

    positions = glyph_x_positions(font, text, x, size_points)
    isempty(positions) && return nothing

    resource = font_resource!(doc, font)
    size = Float32(size_points)

    clipped = clip_bounds_points !== nothing
    if clipped
        bounds = clip_bounds_points
        emit!(doc, "q\n")
        emit!(doc, string(pdf_number(bounds.x), " ", pdf_number(bounds.y), " ",
            pdf_number(bounds.width), " ", pdf_number(bounds.height), " re\nW n\n"))
    end

    set_alpha!(doc, color[4], color[4])
    set_fill_color!(doc, color)
    emit!(doc, string("BT\n/", resource.name, " ", pdf_number(size), " Tf\n"))

    for (index, character) in enumerate(text)
        index > length(positions) && break
        glyph = glyph_id!(resource, character)
        emit!(doc, string("1 0 0 -1 ", pdf_number(positions[index]), " ", pdf_number(y), " Tm\n"))
        emit!(doc, string("<", uppercase(string(glyph, base=16, pad=4)), "> Tj\n"))
    end

    emit!(doc, "ET\n")
    clipped && emit!(doc, "Q\n")
    return nothing
end

function draw_text(backend::PDFBackend, font_face::FontHandle, text::AbstractString,
    x::Float32, y::Float32, size_points::Real, ::Mat4{Float32}, color::Vec4{Float32};
    clip_bounds_points::Union{Rectangle,Nothing}=nothing)

    emit_text(backend.document, font_face, text, x, y, size_points, color, clip_bounds_points)
    return get_global_text_batch()
end

function draw_multiline_text_batched(backend::PDFBackend, font_face::FontHandle,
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
