"""
Emit colormapped matrix data as an image XObject.

The one primitive with no vector form: it is a sampled field, and a rectangle per cell would put
hundreds of thousands of objects in the document for a modest heatmap. The colormap is applied on
the CPU by [`colormap_image`](@ref) — shared with the SVG backend, so both formats orient the data
the same way — and the samples go in as raw RGB under `/FlateDecode`.

The quad is drawn as its axis-aligned bounding box. Every caller passes an axis-aligned quad, so
this is exact rather than an approximation.

An image XObject is drawn into the unit square, so the placement matrix scales it to size. Its `d`
term is negative to undo the page flip, which would otherwise stand the picture on its head.
"""
function draw_matrix_with_colormap(
    backend::PDFBackend,
    data::Matrix{Float32},
    colormap::Symbol,
    ::Tuple{Float32,Float32},
    nan_color::Tuple{Float32,Float32,Float32,Float32},
    ::Tuple{Float32,Float32,Float32,Float32},
    bottom_left_x::Float32, bottom_left_y::Float32,
    bottom_right_x::Float32, bottom_right_y::Float32,
    top_left_x::Float32, top_left_y::Float32,
    top_right_x::Float32, top_right_y::Float32,
    tex_x_min::Float32, tex_y_min::Float32,
    tex_x_max::Float32, tex_y_max::Float32,
    ::Mat4{Float32}
)
    isempty(data) && return nothing
    doc = backend.document

    normalized = apply_colormap_to_matrix(data, colormap)
    pixels = colormap_image(normalized, colormap, nan_color, tex_x_min, tex_y_min, tex_x_max, tex_y_max)
    pixels === nothing && return nothing

    x_min = min(bottom_left_x, bottom_right_x, top_left_x, top_right_x)
    x_max = max(bottom_left_x, bottom_right_x, top_left_x, top_right_x)
    y_min = min(bottom_left_y, bottom_right_y, top_left_y, top_right_y)
    y_max = max(bottom_left_y, bottom_right_y, top_left_y, top_right_y)

    return emit_image(doc, pixels,
        Point2f(x_min, y_min), Point2f(x_max - x_min, 0.0f0), Point2f(0.0f0, y_max - y_min))
end

"""
    emit_image(doc::PDFDocument, pixels, top_left, u_edge, v_edge)

Embed an RGBA image as an image XObject, placed by its **corners**: `top_left` is where the image's
first pixel row starts, `u_edge` runs along that row and `v_edge` down the column from it. See the
SVG backend's method of the same name for why corners rather than a rectangle.

An XObject is drawn into the unit square with its origin at the *bottom* left and y up, while these
coordinates are Fugl's with y down — so the placement matrix maps `(u, v) → (top_left + v_edge) +
u·u_edge − v·v_edge`, which puts the first pixel row at `top_left` and stands the picture the right
way up. An axis-aligned image reduces to the `w 0 0 -h x y` this replaced.

The samples go in as raw RGB under `/FlateDecode`; an image with any pixel less than opaque carries
its alpha as a soft mask (`/SMask`, a gray image of the same size), so a transparent picture — an
icon, a PNG — shows what is behind it. An opaque image (every colormapped one) has no mask.
"""
function emit_image(doc::PDFDocument, pixels::Matrix{RGBA{N0f8}},
    top_left::Point2f, u_edge::Point2f, v_edge::Point2f)

    isempty(pixels) && return nothing

    height, width = size(pixels)
    (width == 0 || height == 0) && return nothing

    samples = Vector{UInt8}(undef, width * height * 3)
    index = 1
    for row in 1:height, column in 1:width
        pixel = pixels[row, column]
        samples[index] = reinterpret(UInt8, red(pixel))
        samples[index+1] = reinterpret(UInt8, green(pixel))
        samples[index+2] = reinterpret(UInt8, blue(pixel))
        index += 3
    end

    mask_entry = ""
    if any(pixel -> alpha(pixel) < 1, pixels)
        alphas = Vector{UInt8}(undef, width * height)
        index = 1
        for row in 1:height, column in 1:width
            alphas[index] = reinterpret(UInt8, alpha(pixels[row, column]))
            index += 1
        end
        mask = stream_object!(doc, alphas; extra_entries=string(
            " /Type /XObject /Subtype /Image /Width ", width, " /Height ", height,
            " /ColorSpace /DeviceGray /BitsPerComponent 8"))
        mask_entry = string(" /SMask ", mask, " 0 R")
    end

    object = stream_object!(doc, samples; extra_entries=string(
        " /Type /XObject /Subtype /Image /Width ", width, " /Height ", height,
        " /ColorSpace /DeviceRGB /BitsPerComponent 8", mask_entry))

    name = string("Im", length(doc.images) + 1)
    push!(doc.images, (name, object))

    origin_x = top_left[1] + v_edge[1]
    origin_y = top_left[2] + v_edge[2]

    emit!(doc, "q\n")
    emit!(doc, string(
        pdf_number(u_edge[1]), " ", pdf_number(u_edge[2]), " ",
        pdf_number(-v_edge[1]), " ", pdf_number(-v_edge[2]), " ",
        pdf_number(origin_x), " ", pdf_number(origin_y), " cm\n"))
    emit!(doc, string("/", name, " Do\n"))
    emit!(doc, "Q\n")
    return nothing
end

"""A `RasterPicture` embedded at its box, as every raster payload is."""
draw_picture(backend::PDFBackend, picture::RasterPicture, x::Float32, y::Float32, width::Float32, height::Float32,
    ::Mat4{Float32}) = emit_image(backend.document, picture.pixels, Point2f(x, y), Point2f(width, 0), Point2f(0, height))
