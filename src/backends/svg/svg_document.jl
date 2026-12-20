"""
A glyph outline defined in the document's `<defs>`: its id, empty for a glyph with no ink (a space),
and the font units in an em, which its path is written in.
"""
struct SVGGlyph
    id::String
    units::Float64
end

"""
An SVG document under construction.

Geometry is written in Fugl's *effective point* space — the same coordinates every drawing
primitive receives — because the root projection is `ortho(0, width, height, 0)`: origin top
left, y growing downward, which is exactly SVG's user space. No projection matrix is ever
applied on the way out; that equivalence is the whole reason the geometry can be copied
through untouched.

`pixels_per_point` is only needed to bring the scissor stack back, since that one is tracked in
device pixels with a bottom-left origin (see [`begin_clip`](@ref)).
"""
mutable struct SVGDocument
    body::IOBuffer
    defs::IOBuffer
    width_points::Float32
    height_points::Float32
    pixels_per_point::Float32
    viewport_height_px::Float32
    # Unit suffix for the root width/height, e.g. "mm". Empty means CSS pixels. The viewBox is
    # always unitless, so one user unit is one of these — a document in mm is what a print or
    # document system wants, and it costs nothing to say so.
    # The size the document declares itself to be, in `units`. Independent of the render size,
    # which is what the viewBox carries — the viewer scales one onto the other. This is how a
    # drawing can be rendered at a useful pixel resolution and still say it is 210 mm across.
    output_width::Float32
    output_height::Float32
    units::String
    # Verbatim CSS placed in the document's <defs><style>.
    stylesheet::String
    # Whether the faces text is drawn in are embedded, and what was drawn in each: the face and its
    # characters, by family and style, so each is embedded once with exactly the glyphs it needs.
    embed_fonts::Bool
    fonts::Dict{String,Tuple{FontHandle,Dict{Char,Int}}}
    # Whether text is written as the outlines of its glyphs, and the glyphs defined so far, by face
    # and glyph number (see `glyph_definition!`).
    text_as_outlines::Bool
    glyphs::Dict{Tuple{Abstraction.FTFont,Int},Union{SVGGlyph,Nothing}}
    next_id::Int
    open_groups::Int
    # Accumulated local -> page affine, one entry per open transform group. Clip rectangles
    # arrive in page space and have to be brought back into the space of whatever group they
    # will be emitted inside.
    transforms::Vector{NTuple{6,Float32}}
end

function SVGDocument(width_points::Float32, height_points::Float32;
    pixels_per_point::Float32=1.0f0, viewport_height_px::Float32=height_points * pixels_per_point,
    output_width::Float32=width_points, output_height::Float32=height_points,
    units::AbstractString="", stylesheet::AbstractString="", embed_fonts::Bool=false,
    text_as_outlines::Bool=false)
    return SVGDocument(IOBuffer(), IOBuffer(), width_points, height_points,
        pixels_per_point, viewport_height_px, output_width, output_height,
        String(units), String(stylesheet), embed_fonts,
        Dict{String,Tuple{FontHandle,Dict{Char,Int}}}(),
        text_as_outlines, Dict{Tuple{Abstraction.FTFont,Int},Union{SVGGlyph,Nothing}}(),
        0, 0, NTuple{6,Float32}[])
end

"""
Serialize a view tree to SVG instead of rasterizing it.

Implements the same primitives as [`GLBackend`](@ref), emitting shapes into an [`SVGDocument`](@ref).
Primitives with no vector meaning (the glyph-atlas debug overlay, cached-texture blits) keep the
inherited no-op, and anything genuinely unrepresentable is listed in `backends/svg/README` terms
in [`render_svg`](@ref).
"""
struct SVGBackend <: RenderBackend
    document::SVGDocument
end

"""
Records resolution-independent geometry: see the generic `vector_output`.
"""
vector_output(::SVGBackend) = true

"""
    current_document()::Union{SVGDocument,Nothing}

The document the active backend writes into, or `nothing` under any other backend.
"""
current_document() = current_backend() isa SVGBackend ? (current_backend()::SVGBackend).document : nothing

# --- emission primitives -------------------------------------------------------------------

emit!(doc::SVGDocument, str::AbstractString) = (print(doc.body, str); nothing)

"""
Format a coordinate for output: fixed to three decimals with trailing zeros stripped, so
`12.0` prints as `12` and the file stays readable and diffable. Non-finite values are pinned to
`0` — an `Inf` from a degenerate transform would otherwise make the whole document unparseable.
"""
function svg_number(value::Real)::String
    isfinite(value) || return "0"
    text = string(round(Float64(value), digits=3))
    endswith(text, ".0") ? text[1:end-2] : text
end

"""
Split an RGBA color into an SVG paint string and its separate opacity, which SVG keeps in its
own attribute rather than in the color.
"""
function svg_paint(color::Vec4{<:Real})::Tuple{String,Float32}
    to_byte(channel) = clamp(round(Int, Float64(channel) * 255), 0, 255)
    paint = string("rgb(", to_byte(color[1]), ",", to_byte(color[2]), ",", to_byte(color[3]), ")")
    return (paint, clamp(Float32(color[4]), 0.0f0, 1.0f0))
end

"""
Render `fill`/`stroke` plus the matching opacity attribute, omitting the opacity when the color
is fully opaque so the common case stays terse.
"""
function paint_attributes(kind::AbstractString, color::Vec4{<:Real})::String
    paint, alpha = svg_paint(color)
    alpha >= 1.0f0 && return string(kind, "=\"", paint, "\"")
    return string(kind, "=\"", paint, "\" ", kind, "-opacity=\"", svg_number(alpha), "\"")
end

"""
Escape the five characters XML cannot carry literally in text content or an attribute value.
"""
function xml_escape(text::AbstractString)::String
    out = replace(text, '&' => "&amp;")
    out = replace(out, '<' => "&lt;")
    out = replace(out, '>' => "&gt;")
    out = replace(out, '"' => "&quot;")
    return replace(out, '\'' => "&apos;")
end

"""
    current_transform(doc::SVGDocument)::NTuple{6,Float32}

The affine mapping the currently open group's coordinates to page coordinates.
"""
current_transform(doc::SVGDocument) = isempty(doc.transforms) ? AFFINE_IDENTITY : doc.transforms[end]

"""
A document-unique id, for the `clipPath` and gradient definitions that SVG can only reference
by name.
"""
function next_id!(doc::SVGDocument, prefix::AbstractString)::String
    doc.next_id += 1
    return string(prefix, doc.next_id)
end

"""
Write a `points="…"` polygon/polyline vertex list.

Accepts any iterable of indexable points, because callers hand it vectors, `view`s into a batch's
point array, and small tuples of computed corners alike.
"""
function points_attribute(vertices)::String
    parts = String[]
    for vertex in vertices
        push!(parts, string(svg_number(vertex[1]), ",", svg_number(vertex[2])))
    end
    return join(parts, " ")
end
