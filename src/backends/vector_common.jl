"""
    dash_pattern_runs(line_style::LinePattern, width::Float32)::Vector{Float32}

The on/off run lengths for a dash pattern, or empty for a solid line.

These are the line shader's own numbers, scaled by its `max(1, width * 0.5)` so a thick line gets
proportionally longer dashes — so a dashed line has the same rhythm in an export as on screen.
"""
function dash_pattern_runs(line_style::LinePattern, width::Float32)::Vector{Float32}
    line_style == SOLID && return Float32[]
    scale = max(1.0f0, width * 0.5f0)
    runs = line_style == DASH ? (8.0f0, 4.0f0) :
           line_style == DOT ? (2.0f0, 4.0f0) :
           (8.0f0, 2.0f0, 2.0f0, 4.0f0)  # DASHDOT: dash, gap, dot, gap
    return Float32[run * scale for run in runs]
end

"""
    stroke_inset(border_width::Float32)::Float32

How far to shrink a shape so a centred stroke covers the same pixels as a shader's inward border.

Fugl's rounded-rectangle and marker shaders grow their border *inward* from the silhouette, while
both SVG and PDF centre a stroke on the path. Shrinking by half the border width puts the two
outlines in the same place.
"""
stroke_inset(border_width::Float32)::Float32 = border_width > 0.0f0 ? border_width / 2.0f0 : 0.0f0

"""
    rounded_rect_spec(vertices, width, height, border_width, corner_radii)

The rectangle a rounded-rectangle primitive actually draws, after its border inset: an
`(x, y, width, height, radii)` tuple in drawing coordinates.

`vertices` is the shared vertex order `generate_rectangle_vertices` produces, whose first entry is
the top-left corner. `radii` is `(top_left, top_right, bottom_right, bottom_left)`, each clamped so
a corner can never exceed half the shorter side — the same clamp the shader applies.
"""
function rounded_rect_spec(vertices::Vector{Point2f}, width::Float32, height::Float32,
    border_width::Float32, corner_radii::Vec4{<:Float32})

    inset = stroke_inset(border_width)
    x = Float32(vertices[1][1]) + inset
    y = Float32(vertices[1][2]) + inset
    inner_width = max(0.0f0, width - border_width)
    inner_height = max(0.0f0, height - border_width)

    max_radius = min(inner_width, inner_height) / 2.0f0
    radii = ntuple(i -> clamp(Float32(corner_radii[i]) - inset, 0.0f0, max_radius), 4)

    return (x, y, inner_width, inner_height, radii)
end

"""
    rounded_rect_frame(vertices, width, height)::Union{Nothing,NTuple{6,Float32}}

The affine carrying a `width × height` box at the origin onto the quad `vertices` (in
`generate_rectangle_vertices`' order), or `nothing` when the quad is an upright box that its first
corner places. A rectangle drawn turned or mirrored — the box of a symbol block at a quarter turn —
arrives as four turned corners, and a vector format's rectangle is upright, so it is drawn upright
inside a group carrying the turn rather than at its first corner unturned.
"""
function rounded_rect_frame(vertices::Vector{Point2f}, width::Float32, height::Float32)
    (length(vertices) < 4 || width <= 0.0f0 || height <= 0.0f0) && return nothing
    top_left = vertices[1]
    across = (vertices[4] - top_left) / width   # top-left → top-right
    down = (vertices[2] - top_left) / height    # top-left → bottom-left
    tolerance = 1.0f-4
    upright = abs(across[1] - 1.0f0) < tolerance && abs(across[2]) < tolerance &&
              abs(down[1]) < tolerance && abs(down[2] - 1.0f0) < tolerance
    upright && return nothing
    return (Float32(across[1]), Float32(across[2]), Float32(down[1]), Float32(down[2]),
        Float32(top_left[1]), Float32(top_left[2]))
end

"""
    emit_placed_rounded_rect(backend, vertices, width, height, fill, border, border_width, radii)

Emit a rounded rectangle wherever its quad lies: directly when it is upright, otherwise upright at
the origin inside a group carrying [`rounded_rect_frame`](@ref). Each backend's `emit_rounded_rect`
spells the upright one.
"""
function emit_placed_rounded_rect(backend, vertices::Vector{Point2f}, width::Float32,
    height::Float32, fill_color_rgba::Vec4{<:Float32}, border_color_rgba::Vec4{<:Float32},
    border_width::Float32, corner_radii::Vec4{<:Float32})

    frame = rounded_rect_frame(vertices, width, height)
    frame === nothing && return emit_rounded_rect(backend, vertices, width, height,
        fill_color_rgba, border_color_rgba, border_width, corner_radii)

    begin_group(backend, frame)
    try
        emit_rounded_rect(backend, [Point2f(0, 0)], width, height, fill_color_rgba,
            border_color_rgba, border_width, corner_radii)
    finally
        end_group(backend)
    end
    return nothing
end

"""
    marker_polygon(center, marker_size, marker_type)::Union{Nothing,NTuple}

The corners of a polygonal marker, or `nothing` for a circle — which every vector format draws
with a dedicated primitive rather than as a polygon.

`marker_size` is the half-extent, matching the marker shaders' `local * marker_size` with `local`
on `[-1, 1]`. The triangle is `triangle_sdf`'s equilateral one, with vertices at `(±s, s/√3)` and
`(0, -2s/√3)`; screen y grows downward, so that last vertex is the one that appears at the top.
"""
function marker_polygon(center::Point2f, marker_size::Float32, marker_type::MarkerType)
    x = Float32(center[1])
    y = Float32(center[2])

    marker_type == CIRCLE && return nothing
    marker_type == CROSS && throw(ArgumentError("a CROSS marker is strokes, not a polygon: see `marker_cross_strokes`"))

    if marker_type == RECTANGLE
        return (Point2f(x - marker_size, y - marker_size),
            Point2f(x + marker_size, y - marker_size),
            Point2f(x + marker_size, y + marker_size),
            Point2f(x - marker_size, y + marker_size))
    end

    base_offset = marker_size / sqrt(3.0f0)
    return (Point2f(x - marker_size, y + base_offset),
        Point2f(x + marker_size, y + base_offset),
        Point2f(x, y - 2 * base_offset))
end

"""
    marker_cross_strokes(center, marker_size, border_width) -> (stroke, stroke)

The two diagonal strokes of a CROSS marker, each two points, to be drawn `border_width` wide with round
ends — the marker shaders' `cross_sdf`: the arms end half a stroke inside the circle of radius
`marker_size`, so their round ends reach it.
"""
function marker_cross_strokes(center::Point2f, marker_size::Float32, border_width::Float32)
    reach = max(0.0f0, marker_size - border_width / 2.0f0) / sqrt(2.0f0)
    x, y = Float32(center[1]), Float32(center[2])
    return ([Point2f(x - reach, y - reach), Point2f(x + reach, y + reach)],
        [Point2f(x - reach, y + reach), Point2f(x + reach, y - reach)])
end

"""
    data_to_screen(transform::PlotTransform, point::Point2f)::Point2f

Apply a plot transform on the CPU.

The GL paths upload data-space points and let the vertex shader do this; a vector backend has no
shader, so the same `p * scale + offset` runs here. It is the shader's arithmetic verbatim, so a
trace lands in the same place either way.
"""
data_to_screen(transform::PlotTransform, point::Point2f)::Point2f =
    Point2f(point[1] * transform.scale[1] + transform.offset[1],
        point[2] * transform.scale[2] + transform.offset[2])

"""
    polyline_runs(x_data, y_data, transform)

Split a trace into runs of consecutive finite points, mapped to screen coordinates.

A NaN sample is a gap, not a position: the GL shader collapses its quad, and a vector backend has
to break the path rather than draw a line across the gap.
"""
function polyline_runs(x_data::Vector{Float32}, y_data::Vector{Float32}, transform::PlotTransform)
    runs = Vector{Point2f}[]
    current = Point2f[]

    for index in eachindex(x_data)
        if isnan(x_data[index]) || isnan(y_data[index])
            length(current) >= 2 && push!(runs, current)
            current = Point2f[]
            continue
        end
        push!(current, data_to_screen(transform, Point2f(x_data[index], y_data[index])))
    end
    length(current) >= 2 && push!(runs, current)
    return runs
end

"""
A polyline the GL path keeps on the GPU under a caller's key (`draw_cached_polyline`), emitted
here from its points each time: a document has no buffers to keep. NaN samples break it into runs,
as on screen.
"""
function emit_cached_polyline(doc, build_points::Function, transform::PlotTransform, color::Vec4{Float32},
    width::Float32, line_style::LinePattern, line_cap::LineCap)
    points = build_points()::Vector{Point2f}
    length(points) < 2 && return nothing
    xs = Float32[p[1] for p in points]
    ys = Float32[p[2] for p in points]
    for run in polyline_runs(xs, ys, transform)
        emit_polyline(doc, run, color, width, line_style, line_cap)
    end
    return nothing
end

"""Consecutive points of a vector of them, as `view` makes it."""
const PointRun = SubArray{Point2f,1,Vector{Point2f},Tuple{UnitRange{Int}},true}

"""
    line_batch_segments(batch)

Iterate a plot `LineBatch`'s segments as `(points, color, width, pattern, cap)` tuples.

The batch is one flat point array carved up by `segment_starts`/`segment_lengths`, with per-point
colour, width, pattern and cap. Each segment takes its appearance from its first point: the
per-point arrays exist so the shader can interpolate along a line, which neither SVG's nor PDF's
uniform stroke can express, and no current caller varies them within a segment.
"""
function line_batch_segments(batch::LineBatch)
    segments = Tuple{PointRun,Vec4{Float32},Float32,LinePattern,LineCap}[]

    for (segment_index, start_index) in enumerate(batch.segment_starts)
        segment_length = batch.segment_lengths[segment_index]
        segment_length < 2 && continue

        first_point = Int(start_index)
        last_point = first_point + Int(segment_length) - 1
        (first_point < 1 || last_point > length(batch.points)) && continue

        push!(segments, (
            view(batch.points, first_point:last_point),
            batch.colors[first_point],
            batch.widths[first_point],
            LinePattern(round(Int, batch.line_patterns[first_point])),
            LineCap(round(Int, batch.line_caps[first_point])),
        ))
    end
    return segments
end

"""
    mesh_polygons(mesh) -> Vector{Tuple{Vector{Point2f},Vec4{Float32}}}

The polygons a `TriangleMesh` should be written out as, in submission order.

Triangles that were added as a quad — the pattern `add_quad!` emits, two triangles over four
consecutive vertices — are merged back into one four-corner polygon. A surface is quads all the way
down, so this halves the shape count of a vector export and removes the diagonal seam that would
otherwise run across every facet where a reader anti-aliases the two triangles against each other.
Anything else is written out triangle by triangle.
"""
function mesh_polygons(mesh::TriangleMesh)
    polygons = Tuple{Vector{Point2f},Vec4{Float32}}[]
    index = 1
    faces = mesh.indices
    while index <= length(faces)
        face = faces[index]
        base = face[1]
        merged = false
        if index < length(faces) && face == NgonFace{3,UInt32}((base, base + UInt32(1), base + UInt32(2)))
            next = faces[index+1]
            if next == NgonFace{3,UInt32}((base + UInt32(2), base + UInt32(3), base))
                push!(polygons, (Point2f[mesh.positions[Int(base)+offset] for offset in 1:4],
                    mesh.colors[Int(base)+1]))
                index += 2
                merged = true
            end
        end
        if !merged
            push!(polygons, (Point2f[mesh.positions[Int(face[corner])+1] for corner in 1:3],
                mesh.colors[Int(face[1])+1]))
            index += 1
        end
    end
    return polygons
end

"""
A batch's `marker_types` are the shader's `Float32` enum codes (`MarkerBatch`), not `MarkerType`
values — the GL path hands them straight to an attribute buffer. A vector backend draws a shape
per marker, so it needs the enum back: `marker_type_of` is that one conversion, in one place for
both formats.
"""
marker_type_of(code::Real)::MarkerType = MarkerType(round(Int, code))
