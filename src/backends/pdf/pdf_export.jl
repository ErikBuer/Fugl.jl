"""
Open a clipped group.

The scissor rect arrives in absolute device pixels measured from the *bottom* of the viewport,
because that is what `glScissor` takes. Drawing coordinates are points from the top, so the rect is
divided by the device scale and its y flipped through the viewport height.

The clip is emitted inside whatever transform groups are already open, while the rect is in page
coordinates, so it is mapped back through the inverse of the accumulated transform — the same
correction the SVG backend makes, for the same reason.
"""
function begin_clip(backend::PDFBackend, rect::Union{Tuple{Int32,Int32,Int32,Int32},Nothing})
    doc = backend.document

    if rect === nothing
        open_group!(doc, AFFINE_IDENTITY)
        return nothing
    end

    scale = doc.pixels_per_point > 0.0f0 ? doc.pixels_per_point : 1.0f0
    pixel_x, pixel_y, pixel_width, pixel_height = rect

    x = Float32(pixel_x) / scale
    width = Float32(pixel_width) / scale
    height = Float32(pixel_height) / scale
    y = (doc.viewport_height_px - Float32(pixel_y) - Float32(pixel_height)) / scale

    to_local = affine_inverse(current_transform(doc))
    corners = (
        affine_apply(to_local, x, y),
        affine_apply(to_local, x + width, y),
        affine_apply(to_local, x + width, y + height),
        affine_apply(to_local, x, y + height),
    )

    open_group!(doc, AFFINE_IDENTITY)
    emit_path!(doc, corners)
    emit!(doc, "W n\n")
    return nothing
end

"""
Clip to a rectangle in the current drawing coordinates. See `with_local_clip`.
"""
function begin_local_clip(backend::PDFBackend, rect::Rectangle)
    doc = backend.document
    open_group!(doc, AFFINE_IDENTITY)
    emit!(doc, string(pdf_number(rect.x), " ", pdf_number(rect.y), " ",
        pdf_number(rect.width), " ", pdf_number(rect.height), " re\nW n\n"))
    return nothing
end

"""
Open a `q` block, recording the transform it adds so nested clips can be placed correctly.

`transform` is the group's own local -> parent affine; what is pushed is its composition with the
enclosing groups, i.e. local -> page.
"""
function open_group!(doc::PDFDocument, transform::NTuple{6,Float32})
    push!(doc.transforms, affine_compose(current_transform(doc), transform))
    doc.open_groups += 1

    emit!(doc, "q\n")
    if transform != AFFINE_IDENTITY
        emit!(doc, string(join((pdf_number(component) for component in transform), " "), " cm\n"))
    end
    return nothing
end

function end_clip(backend::PDFBackend)
    doc = backend.document
    doc.open_groups <= 0 && return nothing
    doc.open_groups -= 1
    isempty(doc.transforms) || pop!(doc.transforms)
    emit!(doc, "Q\n")
    return nothing
end

function begin_group(backend::PDFBackend, transform::NTuple{6,Float32})
    open_group!(backend.document, transform)
    return nothing
end

end_group(backend::PDFBackend) = end_clip(backend)

# --- assembly --------------------------------------------------------------------------------

"""
    resource_dictionary(doc)::String

The page's resource dictionary: every font, transparency state, image and shading the content
stream names.
"""
function resource_dictionary(doc::PDFDocument)::String
    fonts = isempty(doc.fonts) ? "" : string(" /Font << ",
        join((string("/", resource.name, " ", resource.font_object, " 0 R")
              for resource in values(doc.fonts)), " "), " >>")

    gstates = isempty(doc.ext_gstates) ? "" : string(" /ExtGState << ",
        join((string("/", name, " << /Type /ExtGState /ca ", pdf_number(alphas[1]),
            " /CA ", pdf_number(alphas[2]), " >>")
              for (alphas, name) in doc.ext_gstates), " "), " >>")

    xobjects = isempty(doc.images) ? "" : string(" /XObject << ",
        join((string("/", name, " ", object, " 0 R") for (name, object) in doc.images), " "), " >>")

    shadings = isempty(doc.shadings) ? "" : string(" /Shading << ",
        join((string("/", name, " ", object, " 0 R") for (name, object) in doc.shadings), " "), " >>")

    return string("<< /ProcSet [/PDF /Text /ImageC]", fonts, gstates, xobjects, shadings, " >>")
end

"""
    finish_page!(doc::PDFDocument)

Close the page being drawn and keep it, leaving the document ready for the next one.

The page transform is applied here, once, around everything the page drew: it is what makes the
drawing's top-left origin and render units into PDF's bottom-left origin and paper points. Any `q`
left unbalanced by a leaked scissor push is closed too, rather than producing a content stream a
reader will reject.
"""
function finish_page!(doc::PDFDocument)
    content = take!(doc.content)
    for _ in 1:doc.open_groups
        append!(content, codeunits("Q\n"))
    end

    transform = page_transform(doc)
    prologue = Vector{UInt8}(codeunits(string(
        "q\n", join((pdf_number(component) for component in transform), " "), " cm\n")))
    epilogue = Vector{UInt8}(codeunits("Q\n"))

    push!(doc.pages, (vcat(prologue, content, epilogue), doc.page_width, doc.page_height))
    doc.open_groups = 0
    empty!(doc.transforms)
    return nothing
end

"""
    pdf_bytes(doc::PDFDocument)::Vector{UInt8}

Assemble the finished document from the pages `finish_page!` has kept.

Fonts are written here rather than at first use: their widths array and character map enumerate
the glyphs the document actually drew, which is only known now — and across *all* its pages, which
is why a font used on several is embedded once.

Every page names the same resource dictionary. A page may therefore name a font or an image it
does not use, which is allowed and costs nothing; the alternative is tracking per-page usage for no
reader-visible difference.
"""
function pdf_bytes(doc::PDFDocument)::Vector{UInt8}
    for resource in values(doc.fonts)
        write_font_objects!(doc, resource)
    end

    # A document nobody called `finish_page!` on still has to be a PDF: give it the page in hand.
    isempty(doc.pages) && finish_page!(doc)

    resources = resource_dictionary(doc)
    content_objects = [stream_object!(doc, content) for (content, _, _) in doc.pages]

    catalog = reserve_object!(doc)
    pages = reserve_object!(doc)
    page_objects = [reserve_object!(doc) for _ in doc.pages]

    set_object!(doc, catalog, string("<< /Type /Catalog /Pages ", pages, " 0 R >>"))
    set_object!(doc, pages, string("<< /Type /Pages /Kids [",
        join((string(page, " 0 R") for page in page_objects), " "),
        "] /Count ", length(page_objects), " >>"))
    for (index, page) in enumerate(page_objects)
        (_, page_width, page_height) = doc.pages[index]
        # In pieces of a few: `string` of ten or more arguments takes them as `Any`, which
        # `juliac --trim` cannot compile.
        set_object!(doc, page, string(
            string("<< /Type /Page /Parent ", pages, " 0 R /MediaBox [0 0 "),
            string(pdf_number(page_width), " ", pdf_number(page_height), "]"),
            string(" /Resources ", resources, " /Contents ", content_objects[index], " 0 R >>")))
    end

    output = IOBuffer()
    write(output, "%PDF-1.7\n")
    # A comment of high bytes, marking the file as binary for tools that would otherwise treat it
    # as text and mangle line endings.
    write(output, UInt8[0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A])

    offsets = Vector{Int}(undef, length(doc.objects))
    for (number, body) in enumerate(doc.objects)
        offsets[number] = position(output)
        write(output, string(number, " 0 obj\n"))
        write(output, body)
        write(output, "\nendobj\n")
    end

    xref_offset = position(output)
    write(output, string("xref\n0 ", length(doc.objects) + 1, "\n"))
    write(output, "0000000000 65535 f \n")
    for offset in offsets
        # `string(…; pad)`, not `lpad`, which goes through a `repeat` `juliac --trim` does not compile.
        write(output, string(string(offset; pad=10), " 00000 n \n"))
    end

    write(output, string("trailer\n<< /Size ", length(doc.objects) + 1,
        " /Root ", catalog, " 0 R >>\nstartxref\n", xref_offset, "\n%%EOF\n"))

    return take!(output)
end

"""
    PDFPage(ui; width, height, page_width_mm, page_height_mm)

One page of a PDF: the frame to draw, the surface to lay it out on, and the paper it is printed
on.

`width`/`height` are the render surface in Fugl points; `page_width_mm`/`page_height_mm` are what
the paper measures, defaulting to the render size read as PDF points. See [`render_pdf`](@ref) for
why the two are separate.
"""
struct PDFPage
    ui::Callback{AnyView,Tuple{}}  # the page's view, wrapped so it is drawn by static calls
    width::Float32
    height::Float32
    page_width_mm::Union{Float32,Nothing}
    page_height_mm::Union{Float32,Nothing}
end

function PDFPage(ui::F;
    width::Float32=1280.0f0,
    height::Float32=800.0f0,
    page_width_mm::Union{Float32,Nothing}=nothing,
    page_height_mm::Union{Float32,Nothing}=nothing
) where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise

    return PDFPage(wrap_callback(Callback{AnyView,Tuple{}}, ui),
        width, height, page_width_mm, page_height_mm)
end

"""
    render_pdf(ui_function; width, height, freetype, page_width_mm, page_height_mm, compress)::Vector{UInt8}

Build and serialize one frame of `ui_function` as a PDF document.

This is `render_headless` with [`PDFBackend`](@ref) in place of `NullBackend`: no OpenGL context
and no window are involved, the same `interpret_view` pass runs, and the drawing primitives write
operators instead of issuing GL calls. Because it is the real render path, every component exports
without knowing that PDF exists — including components added later.

Geometry, and every decision about what a shape *is*, is shared with [`render_svg`](@ref) through
`backends/vector_common.jl`. The two formats differ only in spelling.

# Page size

`width`/`height` are the render surface in Fugl points. `page_width_mm`/`page_height_mm` are what
the paper measures; leave them out and the page is the render size read as PDF points (1/72 inch).
Giving a physical size lets a drawing be rendered at a useful resolution and still be 297 mm
across — which matters because some stroke widths are specified in screen pixels, and rendering a
297 mm sheet into a 297-unit page would make a 2-pixel gridline 2 mm thick.

# What does not survive the trip

- **Images.** `Image` and any component drawing a textured quad go through `GL.Texture`,
  which needs a live context; without one there is no texture and nothing is emitted. Colormapped
  plot data is the exception — it has a CPU path and is embedded as an image XObject.
- **Anti-aliasing widths.** A vector renderer resolves its own edges, so these are dropped.
- **Per-point gradients along a line.** A stroke has one colour; a batched line takes the colour of
  its first point.
- **Interpolated quads** become a linear ramp along their dominant axis, PDF having no bilinear
  mesh shading short of a type 4 patch.

Text is emitted as real text with the font embedded, so it is selectable, searchable and rendered
in the face it was laid out in.
"""
function render_pdf(
    ui_function::F;
    width::Float32=1280.0f0,
    height::Float32=800.0f0,
    freetype::Bool=true,
    page_width_mm::Union{Float32,Nothing}=nothing,
    page_height_mm::Union{Float32,Nothing}=nothing,
    compress::Bool=true
)::Vector{UInt8} where {F<:Function}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return render_pdf(
        [PDFPage(ui_function; width=width, height=height,
            page_width_mm=page_width_mm, page_height_mm=page_height_mm)];
        freetype=freetype, compress=compress)
end

"""
    render_pdf(pages::AbstractVector{PDFPage}; freetype=true, compress=true)::Vector{UInt8}

Build one PDF out of several frames, one page each.

Every page is rendered exactly as the single-frame method renders its one — same pass, same
primitives — and they share the document, so a font or an image used on more than one is embedded
once. Pages need not be the same size: each carries its own render surface and paper size, which
is what lets a project of differently sized sheets be one file.
"""
function render_pdf(
    pages::AbstractVector{PDFPage};
    freetype::Bool=true,
    compress::Bool=true
)::Vector{UInt8}

    isempty(pages) && throw(ArgumentError("render_pdf needs at least one page"))

    saved_dpi_scaling = CURRENT_DPI_SCALING[]
    saved_freetype = FREETYPE_ENABLED[]
    saved_gl_state = snapshot_gl_state()
    FREETYPE_ENABLED[] = freetype

    millimetres_to_points(value) = value / MM_PER_INCH * PDF_POINTS_PER_INCH
    paper_size(page) = (
        page.page_width_mm === nothing ? page.width : millimetres_to_points(page.page_width_mm),
        page.page_height_mm === nothing ? page.height : millimetres_to_points(page.page_height_mm),
    )

    first_width, first_height = paper_size(first(pages))
    document = PDFDocument(first(pages).width, first(pages).height;
        page_width=first_width, page_height=first_height,
        pixels_per_point=1.0f0, viewport_height_px=first(pages).height, compress=compress)

    try
        with_backend(PDFBackend(document)) do
            for page in pages
                page_width, page_height = paper_size(page)
                begin_page!(document, page.width, page.height;
                    page_width=page_width, page_height=page_height)

                # Per page, not once: the state below is all sized from the surface being drawn,
                # and a project's sheets are not all the same size.
                dpi_scaling = create_dpi_scaling_ref()
                update_dpi_scaling!(dpi_scaling, round(Int, page.width), round(Int, page.height),
                    round(Int, page.width), round(Int, page.height))
                set_current_dpi_scaling!(dpi_scaling)

                initialize_gl_state_headless!(Int32(round(page.width)), Int32(round(page.height)))
                reset_input_clip!()

                projection_matrix = get_orthographic_matrix(0.0f0, page.width, page.height, 0.0f0, -1.0f0, 1.0f0)

                root_view::AbstractView = page.ui()
                interpret_view(
                    root_view,
                    0.0f0, 0.0f0, page.width, page.height,
                    projection_matrix,
                    Point2f(-1.0f0, -1.0f0),
                    Size(page.width, page.height)
                )
                render_overlays()
                finish_page!(document)
            end
        end
    finally
        FREETYPE_ENABLED[] = saved_freetype
        CURRENT_DPI_SCALING[] = saved_dpi_scaling
        restore_gl_state!(saved_gl_state)
    end

    return pdf_bytes(document)
end

"""
    save_pdf(path::AbstractString, ui_function::Function; kwargs...)

Write one frame of `ui_function` to `path` as PDF. Keyword arguments are [`render_pdf`](@ref)'s.
"""
function save_pdf(path::AbstractString, ui_function::F; kwargs...) where {F<:Function}
    open(path, "w") do io
        write(io, render_pdf(ui_function; kwargs...))
    end
    return path
end
