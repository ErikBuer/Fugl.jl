"""
Paint the current path, choosing the operator from what actually has colour.

Returns without painting when neither would show, so an invisible shape costs nothing in the file
rather than being stroked with a transparent pen.
"""
function paint_path!(doc::PDFDocument, fill_color, stroke_color, stroke_width::Float32)
    has_fill = fill_color !== nothing && fill_color[4] > 0.0f0
    has_stroke = stroke_color !== nothing && stroke_color[4] > 0.0f0 && stroke_width > 0.0f0

    if !has_fill && !has_stroke
        emit!(doc, "n\n")
        return nothing
    end

    set_alpha!(doc,
        has_fill ? fill_color[4] : 1.0f0,
        has_stroke ? stroke_color[4] : 1.0f0)
    has_fill && set_fill_color!(doc, fill_color)
    if has_stroke
        set_stroke_color!(doc, stroke_color)
        emit!(doc, string(pdf_number(stroke_width), " w\n"))
    end

    emit!(doc, has_fill && has_stroke ? "B\n" : has_fill ? "f\n" : "S\n")
    return nothing
end

function clear_color_buffer(backend::PDFBackend, red::Float32, green::Float32, blue::Float32, alpha::Float32; depth::Bool=false)
    alpha <= 0.0f0 && return nothing
    doc = backend.document
    emit!(doc, string("0 0 ", pdf_number(doc.width_points), " ", pdf_number(doc.height_points), " re\n"))
    paint_path!(doc, Vec4{Float32}(red, green, blue, alpha), nothing, 0.0f0)
    return nothing
end

"""
Emit a filled polygon from an explicit point list. See the SVG backend's method of the same name.
"""
function emit_filled_polygon(doc::PDFDocument, points, fill_color::Vec4{<:Real})
    fill_color[4] <= 0.0f0 && return nothing
    emit_path!(doc, points) || return nothing
    paint_path!(doc, fill_color, nothing, 0.0f0)
    return nothing
end

function draw_rectangle(backend::PDFBackend, vertices::Vector{Point2f}, color_rgba::Vec4{<:Float32}, ::Mat4{Float32})
    isempty(vertices) && return nothing
    doc = backend.document
    emit_path!(doc, vertices) || return nothing
    paint_path!(doc, color_rgba, nothing, 0.0f0)
    return nothing
end

"""
A four-corner interpolated quad, as an axial shading along whichever axis actually varies.

PDF has no bilinear mesh short of a type 4/5 shading, and the callers — a colour picker's
saturation/value field, "transparent to opaque" overlays — only ever vary along one axis in any
way a reader would notice. A quad whose corners all agree degrades to a flat fill.

Alpha cannot ride along: a PDF shading carries colour only, and varying transparency needs a soft
mask. The average of the four corner alphas is used for the whole quad instead.
"""
function draw_gradient_rectangle(backend::PDFBackend, vertices::Vector{Point2f},
    corner_colors::NTuple{4,Vec4{Float32}}, ::Mat4{Float32})

    isempty(vertices) && return nothing
    doc = backend.document
    top_left, bottom_left, bottom_right, top_right = corner_colors

    channel_delta(a, b) = sum(abs(Float32(a[channel]) - Float32(b[channel])) for channel in 1:4)
    horizontal_delta = channel_delta(top_right, top_left)
    vertical_delta = channel_delta(bottom_left, top_left)

    if horizontal_delta <= eps(Float32) && vertical_delta <= eps(Float32)
        return draw_rectangle(backend, vertices, top_left, get_identity_matrix())
    end

    horizontal = horizontal_delta >= vertical_delta
    start_color, stop_color = horizontal ? (top_left, top_right) : (top_left, bottom_left)

    x_values = Float32[Float32(vertex[1]) for vertex in vertices]
    y_values = Float32[Float32(vertex[2]) for vertex in vertices]
    x_min, x_max = extrema(x_values)
    y_min, y_max = extrema(y_values)

    axis = horizontal ? (x_min, y_min, x_max, y_min) : (x_min, y_min, x_min, y_max)

    exponential = add_object!(doc, string(
        "<< /FunctionType 2 /Domain [0 1] /C0 [",
        pdf_number(start_color[1]), " ", pdf_number(start_color[2]), " ", pdf_number(start_color[3]),
        "] /C1 [",
        pdf_number(stop_color[1]), " ", pdf_number(stop_color[2]), " ", pdf_number(stop_color[3]),
        "] /N 1 >>"))

    shading = add_object!(doc, string(
        "<< /ShadingType 2 /ColorSpace /DeviceRGB /Coords [",
        pdf_number(axis[1]), " ", pdf_number(axis[2]), " ",
        pdf_number(axis[3]), " ", pdf_number(axis[4]),
        "] /Function ", exponential, " 0 R /Extend [true true] >>"))

    name = string("Sh", length(doc.shadings) + 1)
    push!(doc.shadings, (name, shading))

    average_alpha = (Float32(start_color[4]) + Float32(stop_color[4])) / 2.0f0

    emit!(doc, "q\n")
    emit_path!(doc, vertices)
    emit!(doc, "W n\n")
    set_alpha!(doc, average_alpha, average_alpha)
    emit!(doc, string("/", name, " sh\n"))
    emit!(doc, "Q\n")
    return nothing
end

function draw_rounded_rectangle(backend::PDFBackend, vertices::Vector{Point2f},
    width::Float32, height::Float32, fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32}, border_width::Float32, radius::Float32,
    ::Mat4{Float32}, ::Float32)

    length(vertices) < 4 && return nothing
    return emit_placed_rounded_rect(backend, vertices, width, height, fill_color_rgba,
        border_color_rgba, border_width, Vec4{Float32}(radius, radius, radius, radius))
end

function draw_configurable_rectangle(backend::PDFBackend, vertices::Vector{Point2f},
    width::Float32, height::Float32, fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32}, border_width::Float32, corner_radii::Vec4{<:Float32},
    ::Mat4{Float32}, ::Float32)

    length(vertices) < 4 && return nothing
    return emit_placed_rounded_rect(backend, vertices, width, height, fill_color_rgba,
        border_color_rgba, border_width, corner_radii)
end

"""
Shared body of the two rounded-rectangle primitives, matching the SVG backend's through
[`rounded_rect_spec`](@ref).
"""
function emit_rounded_rect(backend::PDFBackend, vertices::Vector{Point2f},
    width::Float32, height::Float32, fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32}, border_width::Float32, corner_radii::Vec4{<:Float32})

    doc = backend.document
    x, y, rect_width, rect_height, radii = rounded_rect_spec(vertices, width, height, border_width, corner_radii)

    if all(r -> r <= eps(Float32), radii)
        emit!(doc, string(pdf_number(x), " ", pdf_number(y), " ",
            pdf_number(rect_width), " ", pdf_number(rect_height), " re\n"))
    else
        emit_rounded_rect_path!(doc, x, y, rect_width, rect_height, radii)
    end

    paint_path!(doc, fill_color_rgba, border_color_rgba, border_width)
    return nothing
end

"""
Circular arc as a cubic Bézier. `4/3 * tan(θ/4)` with θ = 90° is the classic control-point
distance for a quarter circle — the best cubic approximation, off by about one part in 3000.
"""
const QUARTER_CIRCLE_KAPPA = 0.5522847f0

"""
Trace a rectangle with per-corner radii, clockwise from just after the top-left corner.
`radii` is `(top_left, top_right, bottom_right, bottom_left)`.
"""
function emit_rounded_rect_path!(doc::PDFDocument, x::Float32, y::Float32,
    width::Float32, height::Float32, radii::NTuple{4,Float32})

    top_left, top_right, bottom_right, bottom_left = radii
    right = x + width
    bottom = y + height

    line_to(px, py) = emit!(doc, string(pdf_number(px), " ", pdf_number(py), " l\n"))
    curve_to(c1x, c1y, c2x, c2y, px, py) = emit!(doc, string(
        pdf_number(c1x), " ", pdf_number(c1y), " ", pdf_number(c2x), " ", pdf_number(c2y), " ",
        pdf_number(px), " ", pdf_number(py), " c\n"))

    emit!(doc, string(pdf_number(x + top_left), " ", pdf_number(y), " m\n"))

    line_to(right - top_right, y)
    if top_right > 0
        offset = top_right * QUARTER_CIRCLE_KAPPA
        curve_to(right - top_right + offset, y, right, y + top_right - offset, right, y + top_right)
    end

    line_to(right, bottom - bottom_right)
    if bottom_right > 0
        offset = bottom_right * QUARTER_CIRCLE_KAPPA
        curve_to(right, bottom - bottom_right + offset, right - bottom_right + offset, bottom,
            right - bottom_right, bottom)
    end

    line_to(x + bottom_left, bottom)
    if bottom_left > 0
        offset = bottom_left * QUARTER_CIRCLE_KAPPA
        curve_to(x + bottom_left - offset, bottom, x, bottom - bottom_left + offset, x, bottom - bottom_left)
    end

    line_to(x, y + top_left)
    if top_left > 0
        offset = top_left * QUARTER_CIRCLE_KAPPA
        curve_to(x, y + top_left - offset, x + top_left - offset, y, x + top_left, y)
    end

    emit!(doc, "h\n")
    return nothing
end

# --- lines -----------------------------------------------------------------------------------

"""
Stroke one polyline, with the caps, joins and dash rhythm every vector backend agrees on.

Joins are rounded because the tessellator's mitre-free expansion produces a rounded corner, and a
mitre join would grow spikes at sharp angles that are not in the rasterized output.
"""
function emit_polyline(doc::PDFDocument, points, color::Vec4{Float32},
    width::Float32, line_style::LinePattern, line_cap::LineCap)

    length(points) < 2 && return nothing

    runs = dash_pattern_runs(line_style, width)
    emit!(doc, isempty(runs) ? "[] 0 d\n" :
               string("[", join((pdf_number(run) for run in runs), " "), "] 0 d\n"))

    cap_code = line_cap == ROUND_CAP ? 1 : line_cap == SQUARE_CAP ? 2 : 0
    emit!(doc, string(cap_code, " J\n1 j\n"))

    emit_path!(doc, points; close=false)
    paint_path!(doc, nothing, color, width)

    # A dash pattern is part of the graphics state, so it would leak into whatever is stroked next.
    isempty(runs) || emit!(doc, "[] 0 d\n")
    return nothing
end

function draw_line(backend::PDFBackend, points::Vector{Point2f}, color::Vec4{Float32},
    width::Float32, line_style::LinePattern, ::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)
    return emit_polyline(backend.document, points, color, width, line_style, BUTT_CAP)
end

function draw_lines(backend::PDFBackend, lines::Vector{SimpleLine}, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)
    for line in lines
        emit_polyline(backend.document, line.points, line.color, line.width, line.line_style, BUTT_CAP)
    end
    return nothing
end

function draw_lines(backend::PDFBackend, batch::LineBatch, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)
    isempty(batch.points) && return nothing
    for (points, color, width, pattern, cap) in line_batch_segments(batch)
        emit_polyline(backend.document, points, color, width, pattern, cap)
    end
    return nothing
end

# --- markers and traces ----------------------------------------------------------------------

"""
Emit one marker, shrunk by half its border so a centred stroke lands where the shader's inward
border does. A circle is four Béziers, PDF having no ellipse operator.
"""
function emit_marker(doc::PDFDocument, center::Point2f, marker_size::Float32,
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
    size = has_border ? max(0.0f0, marker_size - stroke_inset(border_width)) : marker_size

    corners = marker_polygon(center, size, marker_type)
    if corners === nothing
        emit_circle_path!(doc, Float32(center[1]), Float32(center[2]), size)
    else
        emit_path!(doc, corners)
    end

    paint_path!(doc, fill_color, has_border ? border_color : nothing, border_width)
    return nothing
end

"""
Trace a circle as four Bézier quarters.
"""
function emit_circle_path!(doc::PDFDocument, x::Float32, y::Float32, radius::Float32)
    offset = radius * QUARTER_CIRCLE_KAPPA
    curve_to(c1x, c1y, c2x, c2y, px, py) = emit!(doc, string(
        pdf_number(c1x), " ", pdf_number(c1y), " ", pdf_number(c2x), " ", pdf_number(c2y), " ",
        pdf_number(px), " ", pdf_number(py), " c\n"))

    emit!(doc, string(pdf_number(x + radius), " ", pdf_number(y), " m\n"))
    curve_to(x + radius, y + offset, x + offset, y + radius, x, y + radius)
    curve_to(x - offset, y + radius, x - radius, y + offset, x - radius, y)
    curve_to(x - radius, y - offset, x - offset, y - radius, x, y - radius)
    curve_to(x + offset, y - radius, x + radius, y - offset, x + radius, y)
    emit!(doc, "h\n")
    return nothing
end

function draw_markers(backend::PDFBackend, batch::MarkerBatch, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)
    doc = backend.document
    for index in eachindex(batch.positions)
        emit_marker(doc, batch.positions[index], batch.sizes[index],
            batch.fill_colors[index], batch.border_colors[index],
            batch.border_widths[index], marker_type_of(batch.marker_types[index]))
    end
    return nothing
end

function draw_markers_instanced(backend::PDFBackend, points::Vector{Point2f}, ::UInt,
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

function draw_polyline(backend::PDFBackend, x_data::Vector{Float32}, y_data::Vector{Float32},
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

draw_cached_polyline(backend::PDFBackend, ::UInt, build_points::Function, transform::PlotTransform,
    color::Vec4{Float32}, width::Float32, line_style::LinePattern, line_cap::LineCap, ::Mat4{Float32};
    progress_scale::Float32=1.0f0, anti_aliasing_width::Float32=1.5f0) =
    emit_cached_polyline(backend.document, build_points, transform, color, width, line_style, line_cap)

function draw_polyline_segments(backend::PDFBackend, points::Vector{Point2f}, ::UInt,
    transform::PlotTransform, color::Vec4{Float32}, width::Float32, line_cap::LineCap,
    ::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)

    doc = backend.document
    for first_index in 1:2:(length(points)-1)
        start_point = points[first_index]
        end_point = points[first_index+1]
        (isnan(start_point[1]) || isnan(start_point[2]) ||
         isnan(end_point[1]) || isnan(end_point[2])) && continue
        emit_polyline(doc,
            (data_to_screen(transform, start_point), data_to_screen(transform, end_point)),
            color, width, SOLID, line_cap)
    end
    return nothing
end

"""
A triangle mesh, as one filled-and-stroked path per facet in submission order. See the SVG
backend's method for why each one is stroked in its own fill colour, and `mesh_polygons` for why a
facet is one path rather than two triangles.
"""
function draw_triangle_mesh(backend::PDFBackend, mesh::TriangleMesh, ::Mat4{Float32})
    isempty(mesh.indices) && return nothing
    doc = backend.document
    for (points, color) in mesh_polygons(mesh)
        color[4] <= 0.0f0 && continue
        emit_path!(doc, points) || continue
        paint_path!(doc, color, color, 0.5f0)
    end
    return nothing
end
