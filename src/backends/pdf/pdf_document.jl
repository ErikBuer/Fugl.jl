"""
A PDF document under construction.

Drawing coordinates are Fugl's effective points, exactly as for SVG — but PDF measures its page in
its own points (1/72 inch) from the *bottom* left, with y growing upward. Both differences are
handled once, by the matrix the content stream opens with (see [`page_transform`](@ref)), so every
primitive can emit the coordinates it is handed and ignore the question.
"""
mutable struct PDFDocument
    # Body of each indirect object, indexed by object number. An entry may be empty while its
    # number is reserved but its content not yet written.
    objects::Vector{Vector{UInt8}}
    content::IOBuffer

    width_points::Float32
    height_points::Float32
    # Page size in PDF points (1/72 inch), which is what a reader measures the paper by.
    page_width::Float32
    page_height::Float32

    pixels_per_point::Float32
    viewport_height_px::Float32

    # Resources, keyed so an identical one is written once. `/GS1`-style names are generated.
    ext_gstates::Dict{Tuple{Float32,Float32},String}
    images::Vector{Tuple{String,PDFObjectNumber}}
    shadings::Vector{Tuple{String,PDFObjectNumber}}
    fonts::Dict{String,PDFFontResource}

    compress::Bool
    open_groups::Int
    # Accumulated local -> page affine, one entry per open `q`/`Q` pair that applies a transform.
    transforms::Vector{NTuple{6,Float32}}

    # Pages already finished, as (content bytes, page width, page height) in PDF points. A page
    # moves here when `finish_page!` is called; `content` above is always the page being drawn.
    # Everything else — fonts, images, shadings, transparency states — stays document-wide, so a
    # face used on three pages is embedded once.
    pages::Vector{Tuple{Vector{UInt8},Float32,Float32}}
end

"""
Millimetres per inch, for converting a physical page size into PDF's 1/72-inch points.
"""
const MM_PER_INCH = 25.4f0

"""
PDF points per inch. PDF has no unit of its own: its user space is 1/72 inch by definition, and a
page is sized by saying how many of those it is across.
"""
const PDF_POINTS_PER_INCH = 72.0f0

function PDFDocument(width_points::Float32, height_points::Float32;
    page_width::Float32=width_points, page_height::Float32=height_points,
    pixels_per_point::Float32=1.0f0, viewport_height_px::Float32=height_points * pixels_per_point,
    compress::Bool=true)

    return PDFDocument(
        Vector{UInt8}[], IOBuffer(),
        width_points, height_points, page_width, page_height,
        pixels_per_point, viewport_height_px,
        Dict{Tuple{Float32,Float32},String}(),
        Tuple{String,PDFObjectNumber}[],
        Tuple{String,PDFObjectNumber}[],
        Dict{String,PDFFontResource}(),
        compress, 0, NTuple{6,Float32}[],
        Tuple{Vector{UInt8},Float32,Float32}[]
    )
end

"""
    begin_page!(doc, width_points, height_points; page_width, page_height)

Point the document at the next page's surface: the render size the view tree is laid out in, and
the paper size a reader measures it by.

Separate from `PDFDocument` because a multi-page document is one set of resources over several
surfaces, and the pages need not be the same size — a project of sheets is exactly that.
"""
function begin_page!(doc::PDFDocument, width_points::Float32, height_points::Float32;
    page_width::Float32=width_points, page_height::Float32=height_points)

    doc.width_points = width_points
    doc.height_points = height_points
    doc.page_width = page_width
    doc.page_height = page_height
    doc.viewport_height_px = height_points * doc.pixels_per_point
    return nothing
end

"""
Serialize a view tree to PDF instead of rasterizing it.

Implements the same primitives as [`GLBackend`](@ref), emitting operators into a
[`PDFDocument`](@ref). Shares every geometric decision with [`SVGBackend`](@ref) through
`backends/vector_common.jl`, so the two formats cannot disagree about what a shape is — only about
how it is spelled.
"""
struct PDFBackend <: RenderBackend
    document::PDFDocument
end

vector_output(::PDFBackend) = true

# --- numbers, strings, objects ---------------------------------------------------------------

"""
Format a number for a content stream.

PDF does **not** accept exponent notation, so a value that Julia would print as `1.0e-5` has to be
written out or rounded away; anything non-finite is pinned to zero rather than emitted as a token
no reader will parse.
"""
function pdf_number(value::Real)::String
    isfinite(value) || return "0"

    # `string` switches to exponent notation for large and small magnitudes alike, and a single
    # `3.0e8` anywhere makes the whole content stream unreadable. `writefixed` never does.
    text = Base.Ryu.writefixed(Float64(value), 4)
    text = replace(text, r"\.?0+$" => "")

    (isempty(text) || text == "-" || text == "-0") && return "0"
    return text
end

"""
Escape a PDF literal string — the three characters that would otherwise end it or start an escape.
"""
function pdf_escape(text::AbstractString)::String
    out = replace(text, '\\' => "\\\\")
    out = replace(out, '(' => "\\(")
    return replace(out, ')' => "\\)")
end

"""
    reserve_object!(doc)::PDFObjectNumber

Claim an object number without writing it yet, for the forward references a font or page tree
needs (an object must name its children before their bodies exist).
"""
function reserve_object!(doc::PDFDocument)::PDFObjectNumber
    push!(doc.objects, UInt8[])
    return length(doc.objects)
end

"""
    set_object!(doc, number, body)

Fill in a previously reserved object.
"""
function set_object!(doc::PDFDocument, number::PDFObjectNumber, body::Vector{UInt8})
    doc.objects[number] = body
    return number
end

set_object!(doc::PDFDocument, number::PDFObjectNumber, body::AbstractString) =
    set_object!(doc, number, Vector{UInt8}(codeunits(String(body))))

"""
    add_object!(doc, body)::PDFObjectNumber

Append an indirect object and return its number.
"""
function add_object!(doc::PDFDocument, body)::PDFObjectNumber
    number = reserve_object!(doc)
    return set_object!(doc, number, body)
end

"""
    stream_object!(doc, data; extra_entries, compress)

Add a stream object, compressing it when that is allowed and works.

`extra_entries` is dictionary content spliced in beside `/Length` — a font stream's `/Length1`, an
image's `/Width` and colour space, and so on.
"""
function stream_object!(doc::PDFDocument, data::Vector{UInt8};
    extra_entries::AbstractString="", compress::Bool=doc.compress)::PDFObjectNumber

    payload = data
    filter_entry = ""
    if compress
        compressed = flate_compress(data)
        if compressed !== nothing && length(compressed) < length(data)
            payload = compressed
            filter_entry = " /Filter /FlateDecode"
        end
    end

    header = Vector{UInt8}(codeunits(string(
        "<< /Length ", length(payload), filter_entry, extra_entries, " >>\nstream\n")))
    trailer = Vector{UInt8}(codeunits("\nendstream"))

    return add_object!(doc, vcat(header, payload, trailer))
end

# --- content stream --------------------------------------------------------------------------

emit!(doc::PDFDocument, text::AbstractString) = (print(doc.content, text); nothing)

"""
    page_transform(doc)::NTuple{6,Float32}

The matrix the content stream opens with, taking Fugl's drawing coordinates to PDF page space.

Two changes at once. PDF's origin is the bottom-left corner with y growing upward, while Fugl draws
from the top-left with y growing down — hence the negative `d` and the translation to the top of
the page. And the page is measured in PDF points while the drawing is in render units, so the whole
thing is scaled by their ratio.
"""
function page_transform(doc::PDFDocument)::NTuple{6,Float32}
    scale_x = doc.width_points > 0 ? doc.page_width / doc.width_points : 1.0f0
    scale_y = doc.height_points > 0 ? doc.page_height / doc.height_points : 1.0f0
    return (scale_x, 0.0f0, 0.0f0, -scale_y, 0.0f0, doc.page_height)
end

"""
    current_transform(doc)::NTuple{6,Float32}

The affine mapping the currently open group's coordinates to page-drawing coordinates — the space
clip rectangles arrive in. The page transform above is *not* part of it: primitives and clips both
work in drawing coordinates, and the page transform is applied to everything alike.
"""
current_transform(doc::PDFDocument) = isempty(doc.transforms) ? AFFINE_IDENTITY : doc.transforms[end]

"""
    set_fill_color!(doc, color)
    set_stroke_color!(doc, color)

Select a colour, and the transparency state that goes with it.

PDF keeps opacity out of the colour entirely: it lives in an `ExtGState` resource that has to be
named in the page's resource dictionary and then selected with `gs`. One is created per distinct
(fill, stroke) alpha pair and reused.
"""
function set_fill_color!(doc::PDFDocument, color::Vec4{<:Real})
    emit!(doc, string(pdf_number(color[1]), " ", pdf_number(color[2]), " ",
        pdf_number(color[3]), " rg\n"))
end

function set_stroke_color!(doc::PDFDocument, color::Vec4{<:Real})
    emit!(doc, string(pdf_number(color[1]), " ", pdf_number(color[2]), " ",
        pdf_number(color[3]), " RG\n"))
end

"""
    set_alpha!(doc, fill_alpha, stroke_alpha)

Select the transparency state for the drawing that follows.
"""
function set_alpha!(doc::PDFDocument, fill_alpha::Real, stroke_alpha::Real)
    key = (clamp(Float32(fill_alpha), 0.0f0, 1.0f0), clamp(Float32(stroke_alpha), 0.0f0, 1.0f0))
    name = get!(doc.ext_gstates, key) do
        string("GS", length(doc.ext_gstates) + 1)
    end
    emit!(doc, string("/", name, " gs\n"))
end

"""
    emit_path!(doc, points; close)

Write a polygonal path. The caller follows it with a painting operator (`f`, `S`, `B`) or a
clipping one (`W n`).
"""
function emit_path!(doc::PDFDocument, points; close::Bool=true)
    first_point = true
    for point in points
        emit!(doc, string(pdf_number(point[1]), " ", pdf_number(point[2]),
            first_point ? " m\n" : " l\n"))
        first_point = false
    end
    close && !first_point && emit!(doc, "h\n")
    return !first_point
end
