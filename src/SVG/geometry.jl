"""
The cubic `p0 → p3` that is the straight line between them.
"""
svg_line_controls(p0::Point2f, p3::Point2f) = (p0 + (p3 - p0) / 3, p0 + 2 * (p3 - p0) / 3, p3)

"""
The cubic equal to the quadratic `p0, control, p3`.
"""
svg_quadratic_controls(p0::Point2f, control::Point2f, p3::Point2f) =
    (p0 + 2 * (control - p0) / 3, p3 + 2 * (control - p3) / 3, p3)

"""
Append to `points` the cubics drawing the elliptical arc from `p0` to `p1` as path data describes
it — radii, x-axis rotation [°], large-arc and sweep flags — converted to its centre and angles
(SVG 1.1, appendix F.6.5) and drawn a quarter turn at most per cubic. Radii too small to reach are
scaled up until they do (F.6.6); a zero radius is a straight line.
"""
function svg_arc!(points::Vector{Point2f}, p0::Point2f, p1::Point2f, rx_given::Float64, ry_given::Float64,
    rotation::Float64, large::Bool, sweep::Bool)
    if p0 == p1
        return points
    elseif rx_given == 0 || ry_given == 0
        append!(points, svg_line_controls(p0, p1))
        return points
    end
    φ = deg2rad(rotation)
    cosφ, sinφ = cos(φ), sin(φ)
    dx, dy = (p0[1] - p1[1]) / 2, (p0[2] - p1[2]) / 2
    x1 = cosφ * dx + sinφ * dy
    y1 = -sinφ * dx + cosφ * dy
    # The radii are assigned once: the closures below capture them, and a captured variable
    # assigned twice is boxed, every use of it a dynamic call (which `juliac --trim` refuses).
    λ = x1^2 / rx_given^2 + y1^2 / ry_given^2
    grow = λ > 1 ? sqrt(λ) : 1.0
    rx = abs(rx_given) * grow
    ry = abs(ry_given) * grow
    numerator = rx^2 * ry^2 - rx^2 * y1^2 - ry^2 * x1^2
    denominator = rx^2 * y1^2 + ry^2 * x1^2
    k = sqrt(max(0.0, numerator / denominator)) * (large == sweep ? -1 : 1)
    cx1 = k * rx * y1 / ry
    cy1 = -k * ry * x1 / rx
    cx = cosφ * cx1 - sinφ * cy1 + (p0[1] + p1[1]) / 2
    cy = sinφ * cx1 + cosφ * cy1 + (p0[2] + p1[2]) / 2
    angle(ux, uy, vx, vy) = atan(ux * vy - uy * vx, ux * vx + uy * vy)
    θ1 = angle(1.0, 0.0, (x1 - cx1) / rx, (y1 - cy1) / ry)
    Δθ = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
    if !sweep && Δθ > 0
        Δθ -= 2π
    elseif sweep && Δθ < 0
        Δθ += 2π
    end
    pieces = max(1, ceil(Int, abs(Δθ) / (π / 2) - 1e-9))
    step = Δθ / pieces
    handle = 4 / 3 * tan(step / 4)
    on_ellipse(θ) = Point2f(cx + rx * cos(θ) * cosφ - ry * sin(θ) * sinφ, cy + rx * cos(θ) * sinφ + ry * sin(θ) * cosφ)
    tangent(θ) = Point2f(-rx * sin(θ) * cosφ - ry * cos(θ) * sinφ, -rx * sin(θ) * sinφ + ry * cos(θ) * cosφ)
    for i in 0:(pieces-1)
        a, b = θ1 + i * step, θ1 + (i + 1) * step
        end_point = i == pieces - 1 ? p1 : on_ellipse(b)
        push!(points, on_ellipse(a) + handle * tangent(a), end_point - handle * tangent(b), end_point)
    end
    return points
end

"""
Path data (`d`) as subpaths. Reading stops at the first thing that is not path data, keeping what
came before it, as the specification asks.
"""
function svg_path_subpaths(d::AbstractString)::Vector{SvgSubpath}
    reader = SvgPathReader(svg_path_tokens(d), 1)
    subpaths = SvgSubpath[]
    points = Point2f[]
    position = Point2f(0, 0)
    start = Point2f(0, 0)
    last_cubic::Union{Nothing,Point2f} = nothing      # the previous cubic's second control, for S
    last_quadratic::Union{Nothing,Point2f} = nothing  # the previous quadratic's control, for T
    command = ' '
    function finish!(closed)
        length(points) > 1 && push!(subpaths, SvgSubpath(copy(points), closed))
        empty!(points)
    end
    has_numbers(k) = svg_path_has_numbers(reader, k)
    take() = svg_path_take!(reader)
    while reader.index <= length(reader.tokens)
        token = reader.tokens[reader.index]
        if token isa Char
            command = token
            reader.index += 1
            if command in ('Z', 'z')
                if !isempty(points)
                    position != start && append!(points, svg_line_controls(position, start))
                    finish!(true)
                end
                position = start
                last_cubic = last_quadratic = nothing
                continue
            end
        end
        command == ' ' && break
        relative = islowercase(command)
        origin = relative ? position : Point2f(0, 0)
        kind = uppercase(command)
        if kind == 'M'
            has_numbers(2) || break
            finish!(false)
            position = origin + Point2f(take(), take())
            start = position
            push!(points, position)
            command = relative ? 'l' : 'L'  # Further pairs are lines.
            last_cubic = last_quadratic = nothing
            continue
        end
        isempty(points) && push!(points, position)
        if kind == 'L'
            has_numbers(2) || break
            p = origin + Point2f(take(), take())
            append!(points, svg_line_controls(position, p))
            position = p
            last_cubic = last_quadratic = nothing
        elseif kind == 'H'
            has_numbers(1) || break
            p = Point2f(take() + (relative ? position[1] : 0), position[2])
            append!(points, svg_line_controls(position, p))
            position = p
            last_cubic = last_quadratic = nothing
        elseif kind == 'V'
            has_numbers(1) || break
            p = Point2f(position[1], take() + (relative ? position[2] : 0))
            append!(points, svg_line_controls(position, p))
            position = p
            last_cubic = last_quadratic = nothing
        elseif kind == 'C'
            has_numbers(6) || break
            c1 = origin + Point2f(take(), take())
            c2 = origin + Point2f(take(), take())
            p = origin + Point2f(take(), take())
            push!(points, c1, c2, p)
            position, last_cubic, last_quadratic = p, c2, nothing
        elseif kind == 'S'
            has_numbers(4) || break
            c1 = last_cubic === nothing ? position : 2 * position - last_cubic
            c2 = origin + Point2f(take(), take())
            p = origin + Point2f(take(), take())
            push!(points, c1, c2, p)
            position, last_cubic, last_quadratic = p, c2, nothing
        elseif kind == 'Q'
            has_numbers(4) || break
            control = origin + Point2f(take(), take())
            p = origin + Point2f(take(), take())
            append!(points, svg_quadratic_controls(position, control, p))
            position, last_quadratic, last_cubic = p, control, nothing
        elseif kind == 'T'
            has_numbers(2) || break
            control = last_quadratic === nothing ? position : 2 * position - last_quadratic
            p = origin + Point2f(take(), take())
            append!(points, svg_quadratic_controls(position, control, p))
            position, last_quadratic, last_cubic = p, control, nothing
        elseif kind == 'A'
            has_numbers(7) || break
            rx, ry, rotation = take(), take(), take()
            large, sweep = take() != 0, take() != 0
            p = origin + Point2f(take(), take())
            svg_arc!(points, position, p, rx, ry, rotation, large, sweep)
            position = p
            last_cubic = last_quadratic = nothing
        else
            break
        end
    end
    finish!(false)
    return subpaths
end

"""
Path data's tokens and the next one to read.
"""
mutable struct SvgPathReader
    tokens::Vector{Union{Char,Float64}}
    index::Int
end

"""
Whether the next `k` tokens are all numbers.
"""
svg_path_has_numbers(reader::SvgPathReader, k::Int) =
    reader.index + k - 1 <= length(reader.tokens) &&
    all(j -> reader.tokens[j] isa Float64, reader.index:(reader.index+k-1))

"""
The next token, a number, and move past it.
"""
function svg_path_take!(reader::SvgPathReader)
    value = reader.tokens[reader.index]::Float64
    reader.index += 1
    return value
end

"""
Path data as commands and numbers. An arc's two flags are one character each, so `a1 1 0 01 5 5`
— flags written run together with the next number, as minifiers do — reads as Inkscape writes it.
Scanning stops at anything that is not path data.
"""
function svg_path_tokens(d::AbstractString)::Vector{Union{Char,Float64}}
    tokens = Union{Char,Float64}[]
    command = ' '
    argument = 0
    i = 1
    text = String(d)
    while i <= ncodeunits(text)
        c = Char(codeunit(text, i))
        if c in "MmZzLlHhVvCcSsQqTtAa"
            push!(tokens, c)
            command, argument = c, 0
            i += 1
        elseif isspace(c) || c == ','
            i += 1
        elseif uppercase(command) == 'A' && argument % 7 in (3, 4) && c in ('0', '1')
            push!(tokens, c == '1' ? 1.0 : 0.0)
            argument += 1
            i += 1
        else
            m = match(r"^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?", SubString(text, i))
            m === nothing && break
            push!(tokens, parse(Float64, m.match))
            argument += 1
            i += ncodeunits(m.match)
        end
    end
    return tokens
end

svg_attribute_length(attributes::Dict{String,String}, name::String, reference::Float64) =
    svg_length(get(attributes, name, nothing), 0.0; reference=reference)

"""
The outline of a drawable element, or nothing for an element that has none.
"""
function svg_element_subpaths(tag::String, attributes::Dict{String,String},
    viewport::Tuple{Float64,Float64})::Vector{SvgSubpath}
    w, h = viewport
    diagonal = sqrt((w^2 + h^2) / 2)
    x(name) = svg_attribute_length(attributes, name, w)
    y(name) = svg_attribute_length(attributes, name, h)
    if tag == "path"
        return svg_path_subpaths(get(attributes, "d", ""))
    elseif tag == "rect"
        left, top, width, height = x("x"), y("y"), x("width"), y("height")
        (width > 0 && height > 0) || return SvgSubpath[]
        rx_given, ry_given = haskey(attributes, "rx"), haskey(attributes, "ry")
        rx = rx_given ? x("rx") : ry_given ? y("ry") : 0.0
        ry = ry_given ? y("ry") : rx
        rx, ry = min(max(rx, 0.0), width / 2), min(max(ry, 0.0), height / 2)
        if rx == 0 || ry == 0
            return svg_path_subpaths("M $left $top " * "h $width v $height " * "h $(-width) z")
        end
        # One piece per command: a string interpolating many numbers is built through a tuple
        # too long for inference to follow, which `juliac --trim` refuses.
        corner = "A $rx $ry 0 0 1"
        return svg_path_subpaths("M $(left + rx) $top " * "H $(left + width - rx) " *
            "$corner $(left + width) $(top + ry) " * "V $(top + height - ry) " *
            "$corner $(left + width - rx) $(top + height) " * "H $(left + rx) " *
            "$corner $left $(top + height - ry) " * "V $(top + ry) " *
            "$corner $(left + rx) $top z")
    elseif tag in ("circle", "ellipse")
        cx, cy = x("cx"), y("cy")
        rx, ry = tag == "circle" ? (svg_attribute_length(attributes, "r", diagonal), svg_attribute_length(attributes, "r", diagonal)) :
                 (x("rx"), y("ry"))
        # SVG 2: `auto` (or absent) radius takes the other one.
        tag == "ellipse" && !haskey(attributes, "rx") && (rx = ry)
        tag == "ellipse" && !haskey(attributes, "ry") && (ry = rx)
        (rx > 0 && ry > 0) || return SvgSubpath[]
        quarter = "A $rx $ry 0 0 1"
        return svg_path_subpaths("M $(cx + rx) $cy " * "$quarter $cx $(cy + ry) " * "$quarter $(cx - rx) $cy " *
            "$quarter $cx $(cy - ry) " * "$quarter $(cx + rx) $cy z")
    elseif tag == "line"
        return svg_path_subpaths("M $(x("x1")) $(y("y1")) L $(x("x2")) $(y("y2"))")
    elseif tag in ("polyline", "polygon")
        values = svg_numbers(get(attributes, "points", ""))
        length(values) >= 4 || return SvgSubpath[]
        d = "M " * join(values[1:(2*(length(values)÷2))], " ") * (tag == "polygon" ? " z" : "")
        return svg_path_subpaths(d)
    end
    return SvgSubpath[]
end
