"""
Drawing helpers for the color picker. Everything here builds on
`draw_gradient_rectangle` and `draw_rounded_rectangle` — the picker needs no
shader of its own, since every gradient it shows is a bilinear interpolation between four corner
colors.
"""

"""
Draw the saturation/value field: hue at full brightness in the top-right corner, white at the
top-left, black along the bottom.

Two passes rather than one, because the field is not bilinear in RGB: first a horizontal
white → hue gradient, then a black overlay whose alpha runs 0 at the top to 1 at the bottom.
Multiplying by the value axis this way is what keeps the hue recognisable at every saturation.
"""
function draw_saturation_value_field(
    x::Float32, y::Float32, width::Float32, height::Float32,
    hue::Float32, projection_matrix::Mat4{Float32}
)
    (width > 0 && height > 0) || return

    vertices = generate_rectangle_vertices(x, y, width, height)
    hue_rgba = color_from_hsv(hue, 1.0f0, 1.0f0, 1.0f0)
    white = Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0)

    # (top-left, bottom-left, bottom-right, top-right)
    draw_gradient_rectangle(current_backend(), vertices, (white, white, hue_rgba, hue_rgba), projection_matrix)

    transparent_black = Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.0f0)
    opaque_black = Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 1.0f0)
    draw_gradient_rectangle(current_backend(), vertices, (transparent_black, opaque_black, opaque_black, transparent_black), projection_matrix)
end

"""
Draw the hue strip: the full 0–360° sweep left to right, as six gradient quads (one per 60°
sector) — the corners of each sector are the pure primaries/secondaries, and interpolating
between them is exactly the hue ramp.
"""
function draw_hue_strip(
    x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32}
)
    (width > 0 && height > 0) || return

    segments = 6
    segment_width = width / segments
    for i in 0:(segments-1)
        left_color = color_from_hsv(i * 60.0f0, 1.0f0, 1.0f0, 1.0f0)
        right_color = color_from_hsv((i + 1) * 60.0f0, 1.0f0, 1.0f0, 1.0f0)
        segment_x = x + i * segment_width
        # A hair of overlap, so the seams between segments never show a background-colored line
        # from rounding the quad edges to different pixels.
        segment_vertices = generate_rectangle_vertices(segment_x, y, segment_width + 0.5f0, height)
        draw_gradient_rectangle(current_backend(), segment_vertices, (left_color, left_color, right_color, right_color), projection_matrix)
    end
end

"""
Draw a checkerboard, the conventional "nothing behind this" backdrop that makes a partially
transparent color read as transparent rather than as a darker shade.
"""
function draw_checkerboard(
    x::Float32, y::Float32, width::Float32, height::Float32,
    cell::Float32, color_a::Vec4{Float32}, color_b::Vec4{Float32},
    projection_matrix::Mat4{Float32}
)
    (width > 0 && height > 0 && cell > 0) || return

    columns = ceil(Int, width / cell)
    rows = ceil(Int, height / cell)
    for row in 0:(rows-1), column in 0:(columns-1)
        cell_x = x + column * cell
        cell_y = y + row * cell
        cell_width = min(cell, x + width - cell_x)
        cell_height = min(cell, y + height - cell_y)
        (cell_width > 0 && cell_height > 0) || continue
        color = iseven(row + column) ? color_a : color_b
        draw_rectangle(current_backend(), generate_rectangle_vertices(cell_x, cell_y, cell_width, cell_height), color, projection_matrix)
    end
end

"""
Draw the alpha strip: the current color from fully transparent to fully opaque, over a
checkerboard.
"""
function draw_alpha_strip(
    x::Float32, y::Float32, width::Float32, height::Float32,
    color::Vec4{Float32}, style::ColorPickerStyle, projection_matrix::Mat4{Float32}
)
    (width > 0 && height > 0) || return

    draw_checkerboard(x, y, width, height, style.checker_size, style.checker_color_a, style.checker_color_b, projection_matrix)

    transparent = Vec4{Float32}(color[1], color[2], color[3], 0.0f0)
    opaque = Vec4{Float32}(color[1], color[2], color[3], 1.0f0)
    vertices = generate_rectangle_vertices(x, y, width, height)
    draw_gradient_rectangle(current_backend(), vertices, (transparent, transparent, opaque, opaque), projection_matrix)
end

"""
Draw a swatch of `color` over a checkerboard, so a translucent color shows what it is.
"""
function draw_color_swatch(
    x::Float32, y::Float32, width::Float32, height::Float32,
    color::Vec4{Float32}, corner_radius::Float32,
    border_color::Vec4{Float32}, border_width::Float32,
    style::ColorPickerStyle, projection_matrix::Mat4{Float32}
)
    (width > 0 && height > 0) || return

    if color[4] < 1.0f0
        # The checkerboard is square and the swatch is not: drawn to the swatch's own edges, its
        # corners stick out past the rounding as light specks. Inset so its corners land on the
        # rounded edge (r(1 - 1/√2) from each side), plus half the border, which then covers them.
        inset = min(corner_radius * (1.0f0 - 1.0f0 / sqrt(2.0f0)) + border_width / 2, width / 2, height / 2)
        draw_checkerboard(x + inset, y + inset, width - 2inset, height - 2inset,
            style.checker_size, style.checker_color_a, style.checker_color_b, projection_matrix)
    end

    draw_rounded_rectangle(
        current_backend(),
        generate_rectangle_vertices(x, y, width, height),
        width, height, color, border_color, border_width, corner_radius,
        projection_matrix, style.anti_aliasing_width
    )
end

"""
Draw the ring marker that shows the selected point on the saturation/value field: a light ring
inside a dark one, so it stays visible against every color the field can show.
"""
function draw_picker_marker(
    center_x::Float32, center_y::Float32, style::ColorPickerStyle, projection_matrix::Mat4{Float32}
)
    transparent = Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.0f0)

    outer_radius = style.marker_radius + style.marker_width
    outer_size = 2 * outer_radius
    draw_rounded_rectangle(
        current_backend(),
        generate_rectangle_vertices(center_x - outer_radius, center_y - outer_radius, outer_size, outer_size),
        outer_size, outer_size, transparent, style.marker_outline_color,
        style.marker_width, outer_radius, projection_matrix, style.anti_aliasing_width
    )

    inner_size = 2 * style.marker_radius
    draw_rounded_rectangle(
        current_backend(),
        generate_rectangle_vertices(center_x - style.marker_radius, center_y - style.marker_radius, inner_size, inner_size),
        inner_size, inner_size, transparent, style.marker_color,
        style.marker_width, style.marker_radius, projection_matrix, style.anti_aliasing_width
    )
end

"""
Draw the handle for a horizontal strip (hue or alpha): a vertical bar straddling the strip,
outlined dark on the outside and light on the inside for the same reason as the field marker.
"""
function draw_strip_handle(
    center_x::Float32, strip_y::Float32, strip_height::Float32,
    style::ColorPickerStyle, projection_matrix::Mat4{Float32}
)
    transparent = Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.0f0)
    overhang = 2.0f0

    outer_width = style.handle_width + 2 * style.marker_width
    outer_height = strip_height + 2 * overhang + 2 * style.marker_width
    draw_rounded_rectangle(
        current_backend(),
        generate_rectangle_vertices(center_x - outer_width / 2, strip_y - overhang - style.marker_width, outer_width, outer_height),
        outer_width, outer_height, transparent, style.marker_outline_color,
        style.marker_width, style.corner_radius, projection_matrix, style.anti_aliasing_width
    )

    inner_height = strip_height + 2 * overhang
    draw_rounded_rectangle(
        current_backend(),
        generate_rectangle_vertices(center_x - style.handle_width / 2, strip_y - overhang, style.handle_width, inner_height),
        style.handle_width, inner_height, transparent, style.marker_color,
        style.marker_width, style.corner_radius, projection_matrix, style.anti_aliasing_width
    )
end

"""
Outline a control, drawn after its contents so the border sits on top of the gradient.
"""
function draw_control_border(
    x::Float32, y::Float32, width::Float32, height::Float32,
    style::ColorPickerStyle, projection_matrix::Mat4{Float32}
)
    style.border_width > 0 || return
    transparent = Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.0f0)
    draw_rounded_rectangle(
        current_backend(),
        generate_rectangle_vertices(x, y, width, height),
        width, height, transparent, style.border_color,
        style.border_width, style.corner_radius, projection_matrix, style.anti_aliasing_width
    )
end
