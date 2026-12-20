"""
Each font file's face, opened on first use; `nothing` for one that would not open.
"""
const SVG_TEXT_FONTS = Dict{String,Union{Nothing,FTFont}}()
const SVG_TEXT_LOCK = ReentrantLock()

"""
A glyph's outline in ems (y down, origin on the baseline) and its advance in ems, by font, character and boldness.
"""
const SVG_GLYPH_CACHE = Dict{Tuple{String,Char,Bool},Tuple{Vector{SvgSubpath},Float32}}()

"""Forget the faces and the glyphs read from them."""
function clear_text_fonts!()
    lock(SVG_TEXT_LOCK) do
        empty!(SVG_TEXT_FONTS)
        empty!(SVG_GLYPH_CACHE)
    end
end

"""
The outline and advance of `char` in ems in the font at `font`, emboldened when `bold`; `nothing`
without FreeType or a font that opens. A character the font lacks is its missing-glyph box, as text
views draw it.
"""
function svg_glyph(font::String, char::Char, bold::Bool)::Union{Nothing,Tuple{Vector{SvgSubpath},Float32}}
    # Calling into an uninitialized FreeType (image generation runs no `__init__`) segfaults.
    FreeType.Abstraction.initialized() || return nothing
    lock(SVG_TEXT_LOCK) do
        cached = get(SVG_GLYPH_CACHE, (font, char, bold), nothing)
        cached === nothing || return cached
        face = get!(() -> FreeType.Abstraction.try_load(font), SVG_TEXT_FONTS, font)
        face === nothing && return nothing
        glyph = @lock getfield(face, :lock) svg_read_glyph(getfield(face, :ft_ptr), face, char, bold)
        glyph === nothing || (SVG_GLYPH_CACHE[(font, char, bold)] = glyph)
        return glyph
    end
end

"""
A glyph's outline as the font holds it: contours of points in font units (y down, origin on the
baseline) with each point's kind (see [`svg_decompose_contour`](@ref)), the units in an em, and the
advance in font units.
"""
struct SvgGlyphOutline
    contours::Vector{Tuple{Vector{Point2f},Vector{UInt8}}}
    units::Float64
    advance::Float64
end

"""
Load `char`'s outline, emboldened when `bold`; `nothing` for a glyph that is not an outline (a bitmap
font's). The caller holds the face's lock.
"""
function svg_load_outline(ft_face, face::FTFont, char::Char, bold::Bool)::Union{Nothing,SvgGlyphOutline}
    units = Float64(FreeType.Abstraction.record_field(ft_face, Val(:units_per_EM)))
    units > 0 || return nothing
    index = FreeType.FT_Get_Char_Index(ft_face, UInt32(char))
    FreeType.FT_Load_Glyph(ft_face, index, FreeType.FT_LOAD_NO_SCALE | FreeType.FT_LOAD_NO_BITMAP) == 0 || return nothing
    slot = FreeType.Abstraction.face_glyph_slot(face)
    layout = FreeType.FT_GlyphSlotRec_
    FreeType.Abstraction.record_field(slot, Val(:format)) == FreeType.FT_GLYPH_FORMAT_OUTLINE || return nothing
    outline_pointer = Ptr{FreeType.FT_Outline}(slot + fieldoffset(layout, Base.fieldindex(layout, :outline)))
    # FreeType's own synthetic bold (`FT_GlyphSlot_Embolden`) thickens by a 24th of an em.
    strength = bold ? round(Int, units / 24) : 0
    bold && FreeType.FT_Outline_Embolden(outline_pointer, strength)
    outline = unsafe_load(outline_pointer)
    advance = Float64(FreeType.Abstraction.record_field(slot, Val(:metrics)).horiAdvance + strength)
    points = [Point2f(v.x, -v.y) for v in unsafe_wrap(Array, outline.points, Int(outline.n_points))]
    tags = [UInt8(t) & 0x03 for t in unsafe_wrap(Array, outline.tags, Int(outline.n_points))]
    ends = [Int(e) + 1 for e in unsafe_wrap(Array, outline.contours, Int(outline.n_contours))]
    contours = Tuple{Vector{Point2f},Vector{UInt8}}[]
    first = 1
    for last in ends
        last > first && push!(contours, (points[first:last], tags[first:last]))
        first = last + 1
    end
    return SvgGlyphOutline(contours, units, advance)
end

function svg_read_glyph(ft_face, face::FTFont, char::Char, bold::Bool)
    outline = svg_load_outline(ft_face, face, char, bold)
    outline === nothing && return nothing
    units = outline.units
    subpaths = [svg_glyph_contour([Point2f(p[1] / units, p[2] / units) for p in points], tags)
                for (points, tags) in outline.contours]
    return (subpaths, Float32(outline.advance / units))
end

"""
    svg_decompose_contour(move, line, quadratic, cubic, points, tags)

Walk one contour of at least two points as the segments it draws: `move(start)`, then
`line(from, to)`, `quadratic(from, control, to)` and `cubic(from, control1, control2, to)`, the last
of which ends at the start. A FreeType outline marks each point on the curve (tag 1), a quadratic
control (0) or a cubic control (2); two quadratic controls in a row have an implied on-curve point
midway between them.
"""
function svg_decompose_contour(move::M, line::L, quadratic::Q, cubic::C,
    points::Vector{Point2f}, tags::Vector{UInt8}) where {M,L,Q,C}
    n = length(points)
    # Start on the curve: at an on-curve point, or midway between two quadratic controls.
    first_on = findfirst(==(0x01), tags)
    if first_on === nothing
        points = [(points[1] + points[n]) / 2; points]
        tags = [0x01; tags]
        n += 1
        first_on = 1
    end
    points = circshift(points, 1 - first_on)
    tags = circshift(tags, 1 - first_on)
    at(k) = points[mod1(k, n)]
    tag(k) = tags[mod1(k, n)]
    move(points[1])
    current = points[1]
    k = 2
    while k <= n + 1
        if tag(k) == 0x01
            target = at(k)
            line(current, target)
            k += 1
        elseif tag(k) == 0x00
            control = at(k)
            if tag(k + 1) == 0x00
                target = (control + at(k + 1)) / 2
                k += 1
            else
                target = at(k + 1)
                k += 2
            end
            quadratic(current, control, target)
        else
            target = at(k + 2)
            cubic(current, at(k), at(k + 1), target)
            k += 3
        end
        current = target
    end
    return nothing
end

"""
One contour of a glyph as a closed subpath, every segment a cubic.
"""
function svg_glyph_contour(points::Vector{Point2f}, tags::Vector{UInt8})::SvgSubpath
    path = Point2f[]
    svg_decompose_contour(
        start -> push!(path, start),
        (from, to) -> append!(path, svg_line_controls(from, to)),
        (from, control, to) -> append!(path, svg_quadratic_controls(from, control, to)),
        (_, control1, control2, to) -> push!(path, control1, control2, to),
        points, tags)
    return SvgSubpath(path, true)
end

"""
    svg_glyph_path_data(face, char)::Union{Nothing,Tuple{String,Float64}}

`char`'s outline as path data (`d`) in font units, y down from the origin on the baseline, and the
units in an em; `nothing` for a glyph that is not an outline. The data is empty for one with no ink.

The font's own curves are written — quadratics as quadratics, relative to the point before — which
is exact and far shorter than the cubics in ems that [`svg_glyph`](@ref) reads for drawing.
"""
function svg_glyph_path_data(face::FTFont, char::Char)::Union{Nothing,Tuple{String,Float64}}
    outline = @lock getfield(face, :lock) svg_load_outline(getfield(face, :ft_ptr), face, char, false)
    outline === nothing && return nothing
    data = IOBuffer()
    for (points, tags) in outline.contours
        segments = String[]
        ends_in_line = false
        function segment!(command::String, from::Point2f, targets::Point2f...)
            numbers = String[]
            for target in targets
                push!(numbers, svg_font_unit(target[1] - from[1]), svg_font_unit(target[2] - from[2]))
            end
            push!(segments, string(command, join(numbers, " ")))
            ends_in_line = command == "l"
        end
        svg_decompose_contour(
            start -> push!(segments, string("M", svg_font_unit(start[1]), " ", svg_font_unit(start[2]))),
            (from, to) -> segment!("l", from, to),
            (from, control, to) -> segment!("q", from, control, to),
            (from, control1, control2, to) -> segment!("c", from, control1, control2, to),
            points, tags)
        ends_in_line && pop!(segments)  # `z` draws the line back to the start.
        join(data, segments)
        print(data, "z")
    end
    return (String(take!(data)), outline.units)
end

"""A font unit as text: whole, but for the implied points halfway between two controls."""
svg_font_unit(value::Float32)::String = isinteger(value) ? string(Int(value)) : string(Float64(value))

"""
Whether a `font-weight` is bold: `bold`, `bolder`, or 600 and above.
"""
function svg_bold(weight::AbstractString)::Bool
    weight in ("bold", "bolder") && return true
    value = tryparse(Float64, weight)
    return value !== nothing && value >= 600
end

"""
Text as SVG lays it out: a pen starting at the element's `x`, `y`, moved by each glyph's advance;
a `tspan` may set the pen (`x`, `y`) or move it (`dx`, `dy`). An absolute `x` starts a new chunk,
and each chunk is placed by the `text-anchor` it starts with. Only the first of a list of
coordinates is read. Spaces are collapsed unless `xml:space="preserve"`. Without a font the pen
does not advance, so a chunk's words are kept but its runs are not laid out.
"""
function svg_collect_text!(reader::SvgReader, node::XML.Node, attributes::Dict{String,String},
    ctm::SvgAffine, props::Dict{String,String}, clips::Vector{SvgClip}, opacity::Float32)
    w, h = reader.viewport
    diagonal = sqrt((w^2 + h^2) / 2)
    first_coordinate(attrs, name, reference) =
        let v = split(get(attrs, name, ""), r"[\s,]+"; keepempty=false)
            isempty(v) ? nothing : svg_length(v[1], 0.0; reference=reference)
        end
    pen = Point2f(something(first_coordinate(attributes, "x", w), 0.0), something(first_coordinate(attributes, "y", h), 0.0))
    chunk = Tuple{Vector{SvgSubpath},Dict{String,String}}[]
    chunk_start = pen[1]
    chunk_anchor = get(props, "text-anchor", "start")
    chunk_text = IOBuffer()
    chunk_origin = nothing  # Where the chunk's first run starts, and its properties.
    previous_space = true  # Leading spaces of the element are dropped.
    trailing_space = 0.0f0 # The advance of a collapsed space ending what was laid out, not part of its width.

    function finish_chunk!()
        width = pen[1] - chunk_start - trailing_space
        shift = chunk_anchor == "middle" ? -width / 2 : chunk_anchor == "end" ? -width : 0.0f0
        laid_out = SvgSubpath[]
        for (subpaths, run_props) in chunk
            isempty(subpaths) && continue
            get(run_props, "visibility", "visible") in ("hidden", "collapse") && continue
            moved = shift == 0 ? subpaths : svg_transformed(subpaths, svg_translation(shift, 0))
            append!(laid_out, moved)
            shape = svg_shape(reader, moved, ctm, run_props, clips, opacity)
            shape === nothing || push!(reader.shapes, shape)
        end
        content = rstrip(String(take!(chunk_text)))
        if chunk_origin !== nothing && !isempty(content)
            origin, run_props = chunk_origin
            if !(get(run_props, "visibility", "visible") in ("hidden", "collapse"))
                current = something(svg_color(get(run_props, "color", "black"), RGBA{Float32}(0, 0, 0, 1)), RGBA{Float32}(0, 0, 0, 1))
                bounds = isempty(laid_out) ? (0.0, 0.0, 0.0, 0.0) : svg_bounds(laid_out)
                fill = svg_read_paint(reader, get(run_props, "fill", "black"), current, bounds, ctm)
                size = svg_length(get(run_props, "font-size", nothing), 16.0; reference=diagonal) * svg_length_scale(ctm)
                anchor = chunk_anchor == "middle" ? :middle : chunk_anchor == "end" ? :end : :start
                push!(reader.texts, SvgText(content, svg_apply(ctm, origin), anchor, Float32(size),
                    Float32(atan(ctm.b, ctm.a)), fill,
                    opacity * Float32(clamp(svg_fraction(get(run_props, "fill-opacity", nothing), 1.0), 0, 1))))
            end
        end
        chunk_origin = nothing
        empty!(chunk)
    end

    function add_text!(text::AbstractString, run_props::Dict{String,String})
        preserve = get(run_props, "xml:space", get(attributes, "xml:space", "")) == "preserve"
        text = replace(text, r"[\r\n\t]" => preserve ? " " : "")
        size = Float32(svg_length(get(run_props, "font-size", nothing), 16.0; reference=diagonal))
        spacing = Float32(svg_length(get(run_props, "letter-spacing", "0"), 0.0))
        bold = svg_bold(get(run_props, "font-weight", "normal"))
        subpaths = SvgSubpath[]
        for char in text
            if char == ' ' && !preserve
                previous_space && continue
                previous_space = true
            else
                previous_space = false
            end
            chunk_origin === nothing && (chunk_origin = (pen, run_props))
            print(chunk_text, char)
            reader.font === nothing && continue
            glyph = svg_glyph(reader.font, char, bold)
            glyph === nothing && continue
            outline, advance = glyph
            placed = svg_compose(svg_translation(pen[1], pen[2]), svg_scaling(size, size))
            append!(subpaths, svg_transformed(outline, placed))
            pen += Point2f(advance * size + spacing, 0)
            trailing_space = char == ' ' && !preserve ? advance * size + spacing : 0.0f0
        end
        push!(chunk, (subpaths, run_props))
    end

    function walk!(node::XML.Node, node_props::Dict{String,String})
        for child in something(XML.children(node), XML.Node[])
            type = XML.nodetype(child)
            if type === XML.Text || type === XML.CData
                add_text!(svg_unescape(something(XML.value(child), "")), node_props)
            elseif type === XML.Element && svg_tag(child) in ("tspan", "a", "textpath")
                child_attributes = svg_attributes(child)
                child_props = svg_properties(reader, svg_tag(child), child_attributes, node_props)
                get(child_props, "display", "") == "none" && continue
                x = first_coordinate(child_attributes, "x", w)
                y = first_coordinate(child_attributes, "y", h)
                if x !== nothing
                    finish_chunk!()
                    trailing_space = 0.0f0
                    pen = Point2f(x, pen[2])
                    chunk_start = pen[1]
                    chunk_anchor = get(child_props, "text-anchor", "start")
                end
                y === nothing || (pen = Point2f(pen[1], y))
                pen += Point2f(something(first_coordinate(child_attributes, "dx", w), 0.0),
                    something(first_coordinate(child_attributes, "dy", h), 0.0))
                walk!(child, child_props)
            end
        end
    end

    pen += Point2f(something(first_coordinate(attributes, "dx", w), 0.0), something(first_coordinate(attributes, "dy", h), 0.0))
    walk!(node, props)
    finish_chunk!()
end
