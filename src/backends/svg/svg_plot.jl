"""
Marker outlines, as an SVG element centred on `center`.

The shape itself comes from [`marker_polygon`](@ref) — shared with every vector backend — which
returns `nothing` for a circle, the one marker SVG has a dedicated element for.
"""
function marker_shape(center::Point2f, marker_size::Float32, marker_type::MarkerType)::String
    corners = marker_polygon(center, marker_size, marker_type)
    corners === nothing && return string(
        "<circle cx=\"", svg_number(center[1]), "\" cy=\"", svg_number(center[2]),
        "\" r=\"", svg_number(marker_size), "\" ")
    return string("<polygon points=\"", points_attribute(corners), "\" ")
end

"""
Emit one marker.

The shader grows its border inward from the silhouette (`dist + border_thickness`), while an SVG
stroke is centred on the path, so the shape is shrunk by half the border width to put the two
outlines in the same place.
"""
function emit_marker(doc::SVGDocument, center::Point2f, marker_size::Float32,
    fill_color::Vec4{Float32}, border_color::Vec4{Float32}, border_width::Float32,
    marker_type::MarkerType)

    marker_size <= 0.0f0 && return nothing
    if marker_type == CROSS
        # Strokes in the border colour, as the shader draws it; with no border there is nothing to draw.
        (border_width > 0.0f0 && border_color[4] > 0.0f0) || return nothing
        for stroke in marker_cross_strokes(center, marker_size, border_width)
            emit_polyline(doc, stroke, border_color, border_width, SOLID, ROUND_CAP)
        end
        return nothing
    end
    has_border = border_width > 0.0f0 && border_color[4] > 0.0f0
    inset_size = has_border ? max(0.0f0, marker_size - border_width / 2.0f0) : marker_size

    stroke = has_border ?
             string(paint_attributes("stroke", border_color), " stroke-width=\"", svg_number(border_width), "\"") :
             "stroke=\"none\""

    emit!(doc, string(marker_shape(center, inset_size, marker_type),
        paint_attributes("fill", fill_color), " ", stroke, "/>\n"))
    return nothing
end

function draw_markers(backend::SVGBackend, batch::MarkerBatch, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)

    doc = backend.document
    for index in eachindex(batch.positions)
        emit_marker(doc, batch.positions[index], batch.sizes[index],
            batch.fill_colors[index], batch.border_colors[index],
            batch.border_widths[index], marker_type_of(batch.marker_types[index]))
    end
    return nothing
end

function draw_markers_instanced(backend::SVGBackend, points::Vector{Point2f}, ::UInt,
    transform::PlotTransform, fill_color::Vec4{Float32}, border_color::Vec4{Float32},
    marker_size::Float32, border_width::Float32, marker_type::MarkerType, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)

    doc = backend.document
    for point in points
        # A NaN sample is a gap, not a position: the shader collapses its quad, so skip it here.
        (isnan(point[1]) || isnan(point[2])) && continue
        emit_marker(doc, data_to_screen(transform, point), marker_size,
            fill_color, border_color, border_width, marker_type)
    end
    return nothing
end

"""
Emit one plot trace.

The GL path uploads every point and relies on a scissor rectangle around the plot area to
discard what falls outside. The clip is expressed structurally here — the enclosing `<g>` from
[`begin_clip`](@ref) — so the points can likewise go out untransformed and unculled, and the
viewer does the clipping.

NaN runs break the trace into separate polylines rather than being joined across the gap, which
is what the shader's degenerate-quad handling amounts to.
"""
function draw_polyline(backend::SVGBackend, x_data::Vector{Float32}, y_data::Vector{Float32},
    transform::PlotTransform, ::Rectangle, color::Vec4{Float32}, width::Float32,
    line_style::LinePattern, line_cap::LineCap, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)

    (length(x_data) < 2 || length(x_data) != length(y_data)) && return nothing
    doc = backend.document
    for run in polyline_runs(x_data, y_data, transform)
        emit_polyline(doc, run, color, width, line_style, line_cap)
    end
    return nothing
end

draw_cached_polyline(backend::SVGBackend, ::UInt, build_points::Function, transform::PlotTransform,
    color::Vec4{Float32}, width::Float32, line_style::LinePattern, line_cap::LineCap, ::Mat4{Float32};
    progress_scale::Float32=1.0f0, anti_aliasing_width::Float32=1.5f0) =
    emit_cached_polyline(backend.document, build_points, transform, color, width, line_style, line_cap)

"""
Emit a bundle of independent two-point segments — stems, error bars.

`points` holds each segment's endpoints back to back, so segment `i` is points `2i-1` and `2i`.
Always solid, matching the GL path.
"""
function draw_polyline_segments(backend::SVGBackend, points::Vector{Point2f}, ::UInt,
    transform::PlotTransform, color::Vec4{Float32}, width::Float32, line_cap::LineCap,
    ::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)

    doc = backend.document
    for first_index in 1:2:(length(points)-1)
        start_point = points[first_index]
        end_point = points[first_index+1]
        (isnan(start_point[1]) || isnan(start_point[2]) || isnan(end_point[1]) || isnan(end_point[2])) && continue
        emit_polyline(doc,
            (data_to_screen(transform, start_point), data_to_screen(transform, end_point)),
            color, width, SOLID, line_cap)
    end
    return nothing
end

"""
Emit colormapped matrix data as an embedded raster image.

This is the one primitive with no vector form: it is a sampled field, and a rectangle per cell
would put hundreds of thousands of elements in the document for a modest heatmap. The data is
colormapped on the CPU (see [`colormap_color`](@ref)) and embedded as a base64 PNG, so the file
stays self-contained.

The quad is emitted as its axis-aligned bounding box. Every caller — heatmaps and colorbars —
passes an axis-aligned quad, so this is exact rather than an approximation; a rotated quad would
need a `transform` on the `<image>`, which no caller currently exercises.
"""
function draw_matrix_with_colormap(
    backend::SVGBackend,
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

    normalized = apply_colormap_to_matrix(data, colormap)
    pixels = colormap_image(normalized, colormap, nan_color, tex_x_min, tex_y_min, tex_x_max, tex_y_max)
    pixels === nothing && return nothing

    x_min = min(bottom_left_x, bottom_right_x, top_left_x, top_right_x)
    x_max = max(bottom_left_x, bottom_right_x, top_left_x, top_right_x)
    y_min = min(bottom_left_y, bottom_right_y, top_left_y, top_right_y)
    y_max = max(bottom_left_y, bottom_right_y, top_left_y, top_right_y)

    return emit_image(backend.document, pixels,
        Point2f(x_min, y_min), Point2f(x_max - x_min, 0.0f0), Point2f(0.0f0, y_max - y_min))
end

"""
    emit_image(doc::SVGDocument, pixels, top_left, u_edge, v_edge)

Embed an RGBA image as a base64 PNG, placed by its **corners**: `top_left` is where the image's
first pixel row starts, `u_edge` runs along that row and `v_edge` down the column from it.

Corners rather than a rectangle because an image on a sheet can be *rotated*, and an axis-aligned
`x`/`y`/`width`/`height` cannot say so — a rotated picture would export upright, in a box of the
wrong shape. The two edges are exactly an affine map from the unit box the `<image>` is emitted in,
which is what `transform="matrix(…)"` takes; an unrotated image comes out as the identity scaling
and reads the same as it always did.

Shares its name and signature with the PDF backend's, so a caller drawing primitives of its own writes
one method for both formats.
"""
function emit_image(doc::SVGDocument, pixels::Matrix{RGBA{N0f8}},
    top_left::Point2f, u_edge::Point2f, v_edge::Point2f)

    isempty(pixels) && return nothing

    width = sqrt(u_edge[1]^2 + u_edge[2]^2)
    height = sqrt(v_edge[1]^2 + v_edge[2]^2)
    (width <= 0 || height <= 0) && return nothing

    encoded = encode_png_base64(pixels)
    encoded === nothing && return nothing

    # `matrix(a b c d e f)` maps (x, y) → (a·x + c·y + e, b·x + d·y + f), so the unit-box image
    # lands on the parallelogram the two edges describe.
    a, b = u_edge[1] / width, u_edge[2] / width
    c, d = v_edge[1] / height, v_edge[2] / height

    emit!(doc, string(
        "<image x=\"0\" y=\"0\"",
        " width=\"", svg_number(width), "\" height=\"", svg_number(height), "\"",
        " preserveAspectRatio=\"none\" image-rendering=\"pixelated\"",
        " transform=\"matrix(", svg_number(a), ",", svg_number(b), ",", svg_number(c), ",",
        svg_number(d), ",", svg_number(top_left[1]), ",", svg_number(top_left[2]), ")\"",
        " xlink:href=\"data:image/png;base64,", encoded, "\"/>\n"))
    return nothing
end

"""
A triangle mesh, as one polygon per facet in submission order (see `mesh_polygons`).

Each polygon is stroked in its own fill colour as well as filled. The mesh's facets share their
edges exactly and the GL path draws them with anti-aliasing off, so they tile seamlessly there; an
SVG reader anti-aliases every polygon against what is under it, and two abutting triangles then
show the background through a hairline along their shared edge. A stroke of half a hairline covers
it without changing the shape.
"""
function draw_triangle_mesh(backend::SVGBackend, mesh::TriangleMesh, ::Mat4{Float32})
    isempty(mesh.indices) && return nothing
    document = backend.document
    for (points, color) in mesh_polygons(mesh)
        color[4] <= 0.0f0 && continue
        emit!(document, string("<polygon points=\"", points_attribute(points), "\" ",
            paint_attributes("fill", color), " ", paint_attributes("stroke", color),
            " stroke-width=\"0.5\"/>\n"))
    end
    return nothing
end

"""A `RasterPicture` embedded at its box, as every raster payload is."""
draw_picture(backend::SVGBackend, picture::RasterPicture, x::Float32, y::Float32, width::Float32, height::Float32,
    ::Mat4{Float32}) = emit_image(backend.document, picture.pixels, Point2f(x, y), Point2f(width, 0), Point2f(0, height))
