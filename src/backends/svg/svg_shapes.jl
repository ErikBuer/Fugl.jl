"""
Clear the target to a solid color.

Under a vector backend there is no buffer to clear, so this is a full-page background rectangle.
Framebuffer-backed components never reach it — they render their content directly (see
[`vector_output`](@ref)) — so the only caller is the root frame.
"""
function clear_color_buffer(backend::SVGBackend, red::Float32, green::Float32, blue::Float32, alpha::Float32; depth::Bool=false)
    alpha <= 0.0f0 && return nothing
    doc = backend.document
    emit!(doc, string(
        "<rect x=\"0\" y=\"0\" width=\"", svg_number(doc.width_points),
        "\" height=\"", svg_number(doc.height_points), "\" ",
        paint_attributes("fill", Vec4{Float32}(red, green, blue, alpha)), "/>\n"))
    return nothing
end

function draw_closed_lines(backend::SVGBackend, vertices::Vector{Point2f}, color_rgba::Vec4{<:Float32})
    isempty(vertices) && return nothing
    emit!(backend.document, string(
        "<polygon points=\"", points_attribute(vertices), "\" fill=\"none\" ",
        paint_attributes("stroke", color_rgba), " stroke-width=\"1\"/>\n"))
    return nothing
end

"""
Emit a filled polygon from an explicit point list.

Named the same in every vector backend so a caller holding a document can fill a polygon without
knowing which format it is writing.
"""
function emit_filled_polygon(doc::SVGDocument, points, fill_color::Vec4{<:Real})
    fill_color[4] <= 0.0f0 && return nothing
    emit!(doc, string("<polygon points=\"", points_attribute(points), "\" ",
        paint_attributes("fill", fill_color), "/>\n"))
    return nothing
end

function draw_rectangle(backend::SVGBackend, vertices::Vector{Point2f}, color_rgba::Vec4{<:Float32}, ::Mat4{Float32})
    isempty(vertices) && return nothing
    emit!(backend.document, string(
        "<polygon points=\"", points_attribute(vertices), "\" ",
        paint_attributes("fill", color_rgba), "/>\n"))
    return nothing
end

"""
A four-corner interpolated quad.

SVG has no bilinear mesh gradient, so this approximates the quad with a linear gradient along
whichever axis actually varies. That covers what the primitive is used for — the
saturation/value field of a color picker, and "transparent to opaque" overlays — and degrades to
a flat fill when all four corners agree.
"""
function draw_gradient_rectangle(backend::SVGBackend, vertices::Vector{Point2f},
    corner_colors::NTuple{4,Vec4{Float32}}, ::Mat4{Float32})

    isempty(vertices) && return nothing
    doc = backend.document

    top_left, bottom_left, bottom_right, top_right = corner_colors

    # Pick the dominant axis by comparing the two edge deltas; a horizontal ramp differs left to
    # right, a vertical one top to bottom.
    channel_delta(a, b) = sum(abs(Float32(a[channel]) - Float32(b[channel])) for channel in 1:4)
    horizontal_delta = channel_delta(top_right, top_left)
    vertical_delta = channel_delta(bottom_left, top_left)

    if horizontal_delta <= eps(Float32) && vertical_delta <= eps(Float32)
        return draw_rectangle(backend, vertices, top_left, get_identity_matrix())
    end

    horizontal = horizontal_delta >= vertical_delta
    start_color, stop_color = horizontal ? (top_left, top_right) : (top_left, bottom_left)

    gradient_id = next_id!(doc, "grad")
    start_paint, start_alpha = svg_paint(start_color)
    stop_paint, stop_alpha = svg_paint(stop_color)
    print(doc.defs, string(
        "<linearGradient id=\"", gradient_id, "\" x1=\"0\" y1=\"0\" ",
        "x2=\"", horizontal ? "1" : "0", "\" y2=\"", horizontal ? "0" : "1", "\">",
        "<stop offset=\"0\" stop-color=\"", start_paint, "\" stop-opacity=\"", svg_number(start_alpha), "\"/>",
        "<stop offset=\"1\" stop-color=\"", stop_paint, "\" stop-opacity=\"", svg_number(stop_alpha), "\"/>",
        "</linearGradient>\n"))

    emit!(doc, string("<polygon points=\"", points_attribute(vertices),
        "\" fill=\"url(#", gradient_id, ")\"/>\n"))
    return nothing
end

"""
Emit a rounded rectangle from the vertex order `generate_rectangle_vertices` produces
(top-left, bottom-left, bottom-right, top-right).

The shader insets its border by half a width so the stroke sits inside the box; SVG centres its
stroke on the path, so the rectangle is inset by the same half width here to match.
"""
function draw_rounded_rectangle(backend::SVGBackend, vertices::Vector{Point2f},
    width::Float32, height::Float32, fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32}, border_width::Float32, radius::Float32,
    ::Mat4{Float32}, ::Float32)

    length(vertices) < 4 && return nothing
    corner_radii = Vec4{Float32}(radius, radius, radius, radius)
    return emit_placed_rounded_rect(backend, vertices, width, height, fill_color_rgba,
        border_color_rgba, border_width, corner_radii)
end

function draw_configurable_rectangle(backend::SVGBackend, vertices::Vector{Point2f},
    width::Float32, height::Float32, fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32}, border_width::Float32, corner_radii::Vec4{<:Float32},
    ::Mat4{Float32}, ::Float32)

    length(vertices) < 4 && return nothing
    return emit_placed_rounded_rect(backend, vertices, width, height, fill_color_rgba,
        border_color_rgba, border_width, corner_radii)
end

"""
Shared body of the two rounded-rectangle primitives.

The rectangle it draws — inset for the border, radii clamped — comes from [`rounded_rect_spec`](@ref),
so SVG and PDF cannot disagree about where a rounded corner is. When all four radii agree the output
is a plain `<rect rx ry>`; otherwise it is an explicit path, since SVG's rect has only one radius pair.
"""
function emit_rounded_rect(backend::SVGBackend, vertices::Vector{Point2f},
    width::Float32, height::Float32, fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32}, border_width::Float32, corner_radii::Vec4{<:Float32})

    doc = backend.document
    rect_x, rect_y, rect_width, rect_height, radii =
        rounded_rect_spec(vertices, width, height, border_width, corner_radii)

    stroke = border_width > 0.0f0 && border_color_rgba[4] > 0.0f0 ?
             string(" ", paint_attributes("stroke", border_color_rgba),
        " stroke-width=\"", svg_number(border_width), "\"") :
             " stroke=\"none\""
    fill = paint_attributes("fill", fill_color_rgba)

    if all(r -> abs(r - radii[1]) <= eps(Float32), radii)
        emit!(doc, string("<rect x=\"", svg_number(rect_x), "\" y=\"", svg_number(rect_y),
            "\" width=\"", svg_number(rect_width), "\" height=\"", svg_number(rect_height),
            "\" rx=\"", svg_number(radii[1]), "\" ry=\"", svg_number(radii[1]), "\" ",
            fill, stroke, "/>\n"))
    else
        emit!(doc, string("<path d=\"", rounded_rect_path(rect_x, rect_y, rect_width, rect_height, radii),
            "\" ", fill, stroke, "/>\n"))
    end
    return nothing
end

"""
Build the path data for a rectangle with per-corner radii, walking clockwise from just after the
top-left corner. `radii` is `(top_left, top_right, bottom_right, bottom_left)`.
"""
function rounded_rect_path(x::Float32, y::Float32, width::Float32, height::Float32,
    radii::NTuple{4,Float32})::String

    top_left, top_right, bottom_right, bottom_left = radii
    right = x + width
    bottom = y + height

    arc(radius, to_x, to_y) = radius > 0.0f0 ?
                              string(" A", svg_number(radius), ",", svg_number(radius), " 0 0 1 ", svg_number(to_x), ",", svg_number(to_y)) :
                              string(" L", svg_number(to_x), ",", svg_number(to_y))

    return string(
        "M", svg_number(x + top_left), ",", svg_number(y),
        " L", svg_number(right - top_right), ",", svg_number(y),
        arc(top_right, right, y + top_right),
        " L", svg_number(right), ",", svg_number(bottom - bottom_right),
        arc(bottom_right, right - bottom_right, bottom),
        " L", svg_number(x + bottom_left), ",", svg_number(bottom),
        arc(bottom_left, x, bottom - bottom_left),
        " L", svg_number(x), ",", svg_number(y + top_left),
        arc(top_left, x + top_left, y),
        " Z")
end
