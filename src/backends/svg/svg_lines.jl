"""
    dash_array(line_style::LinePattern, width::Float32)::String

`stroke-dasharray` for a line pattern, or `""` for a solid line. The runs themselves come from
[`dash_pattern_runs`](@ref), shared with every other vector backend.
"""
function dash_array(line_style::LinePattern, width::Float32)::String
    runs = dash_pattern_runs(line_style, width)
    isempty(runs) && return ""
    return join((svg_number(run) for run in runs), ",")
end

"""
    line_cap_name(cap::LineCap)::String

The `stroke-linecap` value for a Fugl line cap.
"""
line_cap_name(cap::LineCap)::String =
    cap == ROUND_CAP ? "round" : cap == SQUARE_CAP ? "square" : "butt"

"""
Emit one stroked polyline. Shared by every line primitive so caps, joins and dash rhythm are
decided in exactly one place.

Joins are rounded because the tessellator's mitre-free expansion produces a rounded-looking
corner, and a `<polyline>` left on SVG's default mitre join would grow spikes at sharp angles
that are not in the rasterized output.
"""
function emit_polyline(doc::SVGDocument, points, color::Vec4{Float32},
    width::Float32, line_style::LinePattern, line_cap::LineCap)

    length(points) < 2 && return nothing
    dashes = dash_array(line_style, width)
    emit!(doc, string(
        "<polyline points=\"", points_attribute(points), "\" fill=\"none\" ",
        paint_attributes("stroke", color),
        " stroke-width=\"", svg_number(width),
        "\" stroke-linecap=\"", line_cap_name(line_cap),
        "\" stroke-linejoin=\"round\"",
        isempty(dashes) ? "" : string(" stroke-dasharray=\"", dashes, "\""), "/>\n"))
    return nothing
end

function draw_line(backend::SVGBackend, points::Vector{Point2f}, color::Vec4{Float32},
    width::Float32, line_style::LinePattern, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)

    return emit_polyline(backend.document, points, color, width, line_style, BUTT_CAP)
end

function draw_lines(backend::SVGBackend, lines::Vector{SimpleLine}, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)

    for line in lines
        emit_polyline(backend.document, line.points, line.color, line.width, line.line_style, BUTT_CAP)
    end
    return nothing
end

"""
Emit a plot `LineBatch`.

The batch is a flat point array carved into segments by `segment_starts`/`segment_lengths`, with
per-point colour, width, pattern and cap. Each segment becomes one polyline, taking its
appearance from its first point — the per-point arrays exist so the shader can interpolate a
gradient along a line, which SVG's uniform stroke cannot express, and no current caller varies
them within a segment.
"""
function draw_lines(backend::SVGBackend, batch::LineBatch, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0)

    isempty(batch.points) && return nothing
    doc = backend.document
    for (points, color, width, pattern, cap) in line_batch_segments(batch)
        emit_polyline(doc, points, color, width, pattern, cap)
    end
    return nothing
end
