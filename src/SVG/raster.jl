"""
How far [px] a flattened curve may stray from the true one.
"""
const SVG_FLATTENING_TOLERANCE = 0.05f0

"""
Samples down each pixel row; coverage across a row is exact.
"""
const SVG_SUBSCANLINES = 16

"""
The largest picture rasterized, in pixels; a bigger one is drawn at this many pixels and scaled
up, rather than costing a quarter of a gigabyte to draw.
"""
const SVG_MAX_RASTER_PIXELS = 2048 * 2048

"""
`polylines` appended with the flattened subpaths, each taken through `t` first: a cubic becomes
enough chords that none strays more than `tolerance` from it, by the bound on a cubic's second
difference (Wang's formula). Returns each polyline with whether its subpath is closed.
"""
function svg_flatten(subpaths::Vector{SvgSubpath}, t::SvgAffine, tolerance::Float32)::Vector{Tuple{Vector{Point2f},Bool}}
    out = Tuple{Vector{Point2f},Bool}[]
    for subpath in subpaths
        source = subpath.points
        length(source) < 4 && continue
        p0 = svg_apply(t, source[1])
        line = [p0]
        for k in 2:3:(length(source)-2)
            p1, p2, p3 = svg_apply(t, source[k]), svg_apply(t, source[k+1]), svg_apply(t, source[k+2])
            second = max(LinearAlgebra.norm(p0 - 2p1 + p2), LinearAlgebra.norm(p1 - 2p2 + p3))
            pieces = clamp(ceil(Int, sqrt(0.75f0 * second / tolerance)), 1, 512)
            for i in 1:(pieces-1)
                s = Float32(i / pieces)
                u = 1 - s
                push!(line, u^3 * p0 + 3u^2 * s * p1 + 3u * s^2 * p2 + s^3 * p3)
            end
            push!(line, p3)
            p0 = p3
        end
        push!(out, (line, subpath.closed))
    end
    return out
end

svg_signed_area(polygon::Vector{Point2f})::Float32 =
    sum((polygon[i][1] * polygon[mod1(i + 1, end)][2] - polygon[mod1(i + 1, end)][1] * polygon[i][2] for i in eachindex(polygon)); init=0.0f0) / 2

"""`polygon` pushed onto `out` wound the way every stroke piece is wound, so their union is filled once."""
function svg_push_wound!(out::Vector{Vector{Point2f}}, polygon::Vector{Point2f})
    svg_signed_area(polygon) > 0 && reverse!(polygon)
    push!(out, polygon)
end

"""
A circle of radius `r` about `c`, its chords within `tolerance` of it.
"""
function svg_circle_polygon(c::Point2f, r::Float32, tolerance::Float32)::Vector{Point2f}
    pieces = r <= tolerance ? 8 : clamp(ceil(Int, π / acos(max(-1.0f0, 1 - tolerance / r))), 8, 256)
    return [c + r * Point2f(cos(2π * i / pieces), sin(2π * i / pieces)) for i in 0:(pieces-1)]
end

"""
`value`, clamped to 0–1, as an 8-bit channel. Converting a `Float32` with `N0f8(value)` keeps a path
that formats an error message, which `juliac --trim` cannot compile.
"""
svg_n0f8(value::Float32)::N0f8 = reinterpret(N0f8, unsafe_trunc(UInt8, round(clamp(value, 0.0f0, 1.0f0) * 255)))

"""
The polyline `points` cut into its dashes, `dashes` alternating on and off from `offset` along it.
"""
function svg_dashed(points::Vector{Point2f}, closed::Bool, dashes::Vector{Float32}, offset::Float32)::Vector{Vector{Point2f}}
    line = closed ? push!(copy(points), points[1]) : points  # not `[points; points[1]]`: a point is a vector too
    period = sum(dashes)
    phase = mod(offset, period)
    index = 1
    while phase >= dashes[index]
        phase -= dashes[index]
        index = mod1(index + 1, length(dashes))
    end
    remaining = dashes[index] - phase  # left of the dash or gap we are in
    on = isodd(index)
    pieces = Vector{Point2f}[]
    current = on ? [line[1]] : Point2f[]
    for k in 1:(length(line)-1)
        a, b = line[k], line[k+1]
        length_ab = LinearAlgebra.norm(b - a)
        travelled = 0.0f0
        while length_ab - travelled > remaining
            travelled += remaining
            p = a + (b - a) * (travelled / length_ab)
            if on
                push!(current, p)
                push!(pieces, current)
                current = Point2f[]
            else
                current = [p]
            end
            on = !on
            index = mod1(index + 1, length(dashes))
            remaining = dashes[index]
        end
        remaining -= length_ab - travelled
        on && push!(current, b)
    end
    on && length(current) > 1 && push!(pieces, current)
    return pieces
end

"""
The polygons a stroke of `width` along each polyline covers: a rectangle per segment, a join at
every corner (`:miter` falling back to a bevel past `miter_limit`, `:round`, `:bevel`) and a cap at
each end of an open one (`:butt`, `:round`, `:square`). A subpath of no length is a dot under a
round or square cap and nothing under a butt one, as the specification has it.
"""
function svg_stroke_polygons(polylines::Vector{Tuple{Vector{Point2f},Bool}}, width::Float32, cap::Symbol,
    join::Symbol, miter_limit::Float32, tolerance::Float32)::Vector{Vector{Point2f}}
    out = Vector{Point2f}[]
    hw = width / 2
    for (raw, closed) in polylines
        points = Point2f[raw[1]]
        for p in raw
            LinearAlgebra.norm(p - last(points)) > 1.0f-4 && push!(points, p)
        end
        closed && length(points) > 2 && LinearAlgebra.norm(points[1] - last(points)) <= 1.0f-4 && pop!(points)
        n = length(points)
        if n == 1
            cap === :round && svg_push_wound!(out, svg_circle_polygon(points[1], hw, tolerance))
            cap === :square && svg_push_wound!(out, [points[1] + Point2f(sx * hw, sy * hw) for (sx, sy) in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
            continue
        end
        closed = closed && n > 2
        segments = closed ? n : n - 1
        direction(k) = LinearAlgebra.normalize(points[mod1(k + 1, n)] - points[k])
        normal(d) = Point2f(-d[2], d[1])
        for k in 1:segments
            a, b = points[k], points[mod1(k + 1, n)]
            d = direction(k)
            if !closed && cap === :square
                k == 1 && (a -= d * hw)
                k == segments && (b += d * hw)
            end
            m = normal(d) * hw
            svg_push_wound!(out, [a + m, b + m, b - m, a - m])
        end
        corners = closed ? (1:n) : (2:(n-1))
        for k in corners
            d0, d1 = direction(mod1(k - 1, n)), direction(k)
            v = points[k]
            turn = d0[1] * d1[2] - d0[2] * d1[1]
            (abs(turn) < 1.0f-6 && LinearAlgebra.dot(d0, d1) > 0) && continue
            if join === :round
                svg_push_wound!(out, svg_circle_polygon(v, hw, tolerance))
                continue
            end
            side = turn > 0 ? -1.0f0 : 1.0f0  # the outside of the turn
            n0, n1 = side * normal(d0) * hw, side * normal(d1) * hw
            bisector = n0 + n1
            cosine_half = LinearAlgebra.norm(bisector) / (2hw)  # cos of half the angle between the offsets
            if join === :miter && cosine_half > 1.0f-6 && 1 / cosine_half <= miter_limit
                tip = v + LinearAlgebra.normalize(bisector) * (hw / cosine_half)
                svg_push_wound!(out, [v, v + n0, tip, v + n1])
            else
                svg_push_wound!(out, [v, v + n0, v + n1])
            end
        end
        if !closed && cap === :round
            svg_push_wound!(out, svg_circle_polygon(points[1], hw, tolerance))
            svg_push_wound!(out, svg_circle_polygon(points[n], hw, tolerance))
        end
    end
    return out
end

"""
One polygon edge, top to bottom: its x at `top`, its slope, and +1 or -1 for which way it ran.
"""
struct SvgEdge
    top::Float32
    bottom::Float32
    x_top::Float32
    slope::Float32
    winding::Int8
end

"""
Fill `mask` (columns × rows) with the coverage of `polygons` — each implicitly closed — under the
nonzero or even-odd rule, and return the pixel box written, `(columns, rows)`, empty when nothing
is covered. Coverage outside the box is left as it was: the caller reads only the box.
"""
function svg_coverage!(mask::Matrix{Float32}, polygons::Vector{Vector{Point2f}}, evenodd::Bool)
    width, height = size(mask)
    edges = SvgEdge[]
    xmin, xmax = Inf32, -Inf32
    for polygon in polygons, i in eachindex(polygon)
        a, b = polygon[i], polygon[mod1(i + 1, length(polygon))]
        a[2] == b[2] && continue
        winding = a[2] < b[2] ? Int8(1) : Int8(-1)
        top, bottom = a[2] < b[2] ? (a, b) : (b, a)
        push!(edges, SvgEdge(top[2], bottom[2], top[1], (bottom[1] - top[1]) / (bottom[2] - top[2]), winding))
        xmin = min(xmin, a[1], b[1])
        xmax = max(xmax, a[1], b[1])
    end
    isempty(edges) && return (1:0, 1:0)
    sort!(edges; by=e -> e.top)
    row_first = max(1, floor(Int, edges[1].top) + 1)
    row_last = min(height, ceil(Int, maximum(e -> e.bottom, edges)))
    column_first = max(1, floor(Int, xmin) + 1)
    column_last = min(width, ceil(Int, xmax))
    (row_first > row_last || column_first > column_last) && return (1:0, 1:0)

    partial = zeros(Float32, width + 2)
    full = zeros(Float32, width + 2)
    active = SvgEdge[]
    crossings = Tuple{Float32,Int8}[]
    next_edge = 1
    weight = 1.0f0 / SVG_SUBSCANLINES
    for row in row_first:row_last
        for sub in 0:(SVG_SUBSCANLINES-1)
            y = row - 1 + (sub + 0.5f0) * weight
            while next_edge <= length(edges) && edges[next_edge].top <= y
                push!(active, edges[next_edge])
                next_edge += 1
            end
            filter!(e -> e.bottom > y, active)
            isempty(active) && continue
            empty!(crossings)
            for e in active
                e.top <= y && push!(crossings, (e.x_top + (y - e.top) * e.slope, e.winding))
            end
            sort!(crossings; by=first)
            inside = 0
            for k in 1:(length(crossings)-1)
                inside += crossings[k][2]
                (evenodd ? isodd(inside) : inside != 0) || continue
                xa = clamp(crossings[k][1], 0.0f0, Float32(width))
                xb = clamp(crossings[k+1][1], 0.0f0, Float32(width))
                xb > xa || continue
                ia, ib = floor(Int, xa), floor(Int, xb)
                if ia == ib
                    partial[ia+1] += weight * (xb - xa)
                else
                    partial[ia+1] += weight * (ia + 1 - xa)
                    if ib > ia + 1
                        full[ia+2] += weight
                        full[ib+1] -= weight
                    end
                    partial[ib+1] += weight * (xb - ib)
                end
            end
        end
        running = 0.0f0
        for column in column_first:column_last
            running += full[column]
            mask[column, row] = min(1.0f0, partial[column] + running)
        end
        fill!(view(partial, column_first:(column_last+1)), 0.0f0)
        fill!(view(full, column_first:(column_last+1)), 0.0f0)
    end
    return (column_first:column_last, row_first:row_last)
end

"""
The colour at `t` along a gradient's stops, `t` spread beyond 0…1 as the gradient says.
"""
function svg_gradient_color(stops::Vector{SvgGradientStop}, spread::Symbol, t::Float32)::RGBA{Float32}
    t = spread === :repeat ? t - floor(t) : spread === :reflect ? 1 - abs(mod(t, 2.0f0) - 1) : clamp(t, 0.0f0, 1.0f0)
    t <= stops[1].offset && return stops[1].color
    t >= stops[end].offset && return stops[end].color
    for k in 2:length(stops)
        if t <= stops[k].offset
            a, b = stops[k-1], stops[k]
            span = b.offset - a.offset
            s = span > 0 ? (t - a.offset) / span : 1.0f0
            return RGBA{Float32}(a.color.r + s * (b.color.r - a.color.r), a.color.g + s * (b.color.g - a.color.g),
                a.color.b + s * (b.color.b - a.color.b), a.color.alpha + s * (b.color.alpha - a.color.alpha))
        end
    end
    return stops[end].color
end

svg_paint_color(paint::SvgColorPaint, ::Point2f)::RGBA{Float32} = paint.color

function svg_paint_color(paint::SvgLinearGradient, p::Point2f)::RGBA{Float32}
    q = svg_apply(paint.from_document, p)
    axis = paint.stop - paint.start
    length_squared = LinearAlgebra.dot(axis, axis)
    t = length_squared > 0 ? LinearAlgebra.dot(q - paint.start, axis) / length_squared : 1.0f0
    return svg_gradient_color(paint.stops, paint.spread, t)
end

function svg_paint_color(paint::SvgRadialGradient, p::Point2f)::RGBA{Float32}
    q = svg_apply(paint.from_document, p)
    return svg_gradient_color(paint.stops, paint.spread, LinearAlgebra.norm(q - paint.center) / paint.radius)
end

"""
Composite `paint` at `alpha` through `mask` (and `clip`, where there is one) over `canvas`
(4 × columns × rows, premultiplied), within the box. `to_document` takes a pixel's centre to the
document, where a gradient is evaluated.
"""
function svg_composite!(canvas::Array{Float32,3}, mask::Matrix{Float32}, clip::Union{Nothing,Matrix{Float32}},
    box, paint::AnySvgPaint, alpha::Float32, to_document::SvgAffine)
    columns, rows = box
    solid = paint isa SvgColorPaint
    for row in rows, column in columns
        coverage = mask[column, row] * alpha
        clip === nothing || (coverage *= clip[column, row])
        coverage <= 0 && continue
        color = solid ? paint.color : svg_paint_color(paint, svg_apply(to_document, Point2f(column - 0.5f0, row - 0.5f0)))
        a = color.alpha * coverage
        a <= 0 && continue
        keep = 1 - a
        canvas[1, column, row] = color.r * a + canvas[1, column, row] * keep
        canvas[2, column, row] = color.g * a + canvas[2, column, row] * keep
        canvas[3, column, row] = color.b * a + canvas[3, column, row] * keep
        canvas[4, column, row] = a + canvas[4, column, row] * keep
    end
end

"""The coverage of a shape's clip paths, multiplied, over the whole picture; `nothing` with none."""
function svg_clip_mask(clips::Vector{SvgClip}, to_pixels::SvgAffine, columns::Int, rows::Int)::Union{Nothing,Matrix{Float32}}
    isempty(clips) && return nothing
    result = ones(Float32, columns, rows)
    for clip in clips
        union = zeros(Float32, columns, rows)
        region_mask = Matrix{Float32}(undef, columns, rows)
        for (subpaths, evenodd) in clip.regions
            polygons = [line for (line, _) in svg_flatten(subpaths, to_pixels, SVG_FLATTENING_TOLERANCE)]
            box = svg_coverage!(region_mask, polygons, evenodd)
            for row in box[2], column in box[1]
                union[column, row] = max(union[column, row], region_mask[column, row])
            end
        end
        result .*= union
    end
    return result
end

"""
`drawing` drawn into `columns` × `rows` pixels, stretched to fill them, as a picture: row 1 at the
top, colours not premultiplied.
"""
function rasterize_svg(drawing::SvgDrawing, columns::Int, rows::Int)::Matrix{RGBA{N0f8}}
    columns, rows = max(columns, 1), max(rows, 1)
    canvas = zeros(Float32, 4, columns, rows)
    mask = Matrix{Float32}(undef, columns, rows)
    sx = drawing.width > 0 ? columns / drawing.width : 1.0f0
    sy = drawing.height > 0 ? rows / drawing.height : 1.0f0
    to_pixels = svg_scaling(sx, sy)
    to_document = svg_scaling(1 / sx, 1 / sy)
    length_scale = Float32(sqrt(sx * sy))
    for shape in drawing.shapes
        clip = svg_clip_mask(shape.clips, to_pixels, columns, rows)
        polylines = svg_flatten(shape.subpaths, to_pixels, SVG_FLATTENING_TOLERANCE)
        isempty(polylines) && continue
        fill, stroke = shape.fill, shape.stroke
        if fill !== nothing
            box = svg_coverage!(mask, [line for (line, _) in polylines], shape.evenodd)
            svg_composite!(canvas, mask, clip, box, fill, shape.opacity * shape.fill_opacity, to_document)
        end
        if stroke !== nothing
            width = shape.stroke_width * length_scale
            # A hairline narrower than a pixel is drawn a pixel wide and correspondingly fainter.
            fade = min(1.0f0, width)
            lines = if isempty(shape.dashes)
                polylines
            else
                [(piece, false) for (line, closed) in polylines
                 for piece in svg_dashed(line, closed, shape.dashes .* length_scale, shape.dash_offset * length_scale)]
            end
            polygons = svg_stroke_polygons(lines, max(width, 1.0f0), shape.linecap, shape.linejoin, shape.miter_limit,
                SVG_FLATTENING_TOLERANCE)
            box = svg_coverage!(mask, polygons, false)
            svg_composite!(canvas, mask, clip, box, stroke, shape.opacity * shape.stroke_opacity * fade, to_document)
        end
    end
    pixels = Matrix{RGBA{N0f8}}(undef, rows, columns)
    for row in 1:rows, column in 1:columns
        a = canvas[4, column, row]
        channel(c) = svg_n0f8(canvas[c, column, row] / a)
        pixels[row, column] = a <= 0 ? RGBA{N0f8}(0, 0, 0, 0) :
                              RGBA{N0f8}(channel(1), channel(2), channel(3), svg_n0f8(a))
    end
    return pixels
end
