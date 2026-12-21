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
    # Start on the curve: at an on-curve point, or midway between two quadratic controls. The
    # contour is rotated to start there under new names: `at` and `tag` read it, and a variable a
    # closure reads must not be reassigned (it would be boxed, and every read a dynamic call).
    first_on = findfirst(==(0x01), tags)
    if first_on === nothing
        # Built as a list of points: `[midpoint; points]` would splice the midpoint's two
        # coordinates in, a `Point2f` being a vector itself.
        on_curve_points = pushfirst!(copy(points), (points[1] + points[end]) / 2)
        on_curve_tags = pushfirst!(copy(tags), 0x01)
        first_on = 1
    else
        on_curve_points = points
        on_curve_tags = tags
    end
    contour = circshift(on_curve_points, 1 - first_on)
    contour_tags = circshift(on_curve_tags, 1 - first_on)
    n = length(contour)
    at(k) = contour[mod1(k, n)]
    tag(k) = contour_tags[mod1(k, n)]
    move(contour[1])
    current = contour[1]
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
    pen = Point2f(something(svg_first_coordinate(attributes, "x", w), 0.0),
        something(svg_first_coordinate(attributes, "y", h), 0.0))
    layout = SvgTextLayout(reader, attributes, ctm, clips, opacity, sqrt((w^2 + h^2) / 2),
        pen, Tuple{Vector{SvgSubpath},Dict{String,String}}[], pen[1], get(props, "text-anchor", "start"),
        IOBuffer(), nothing, true, 0.0f0)
    svg_move_pen!(layout, attributes)
    svg_walk_text!(layout, node, props)
    svg_finish_chunk!(layout)
end

"""
A `<text>` element being laid out: what it is drawn into, and the pen and chunk so far.
"""
mutable struct SvgTextLayout
    reader::SvgReader
    attributes::Dict{String,String}  # the `<text>` element's own
    ctm::SvgAffine
    clips::Vector{SvgClip}
    opacity::Float32
    diagonal::Float64  # the viewport's, for percentages of a font size
    pen::Point2f
    chunk::Vector{Tuple{Vector{SvgSubpath},Dict{String,String}}}
    chunk_start::Float32
    chunk_anchor::String
    chunk_text::IOBuffer
    chunk_origin::Union{Nothing,Tuple{Point2f,Dict{String,String}}}  # where the chunk's first run starts, and its properties
    previous_space::Bool  # leading spaces of the element are dropped
    trailing_space::Float32  # the advance of a collapsed space ending what was laid out, not part of its width
end

"""The first of a list of coordinates, or nothing when there is none."""
function svg_first_coordinate(attrs::Dict{String,String}, name::String, reference::Float64)
    v = split(get(attrs, name, ""), r"[\s,]+"; keepempty=false)
    return isempty(v) ? nothing : svg_length(v[1], 0.0; reference=reference)
end

"""Move the pen by an element's `dx`, `dy`."""
function svg_move_pen!(layout::SvgTextLayout, attrs::Dict{String,String})
    w, h = layout.reader.viewport
    layout.pen += Point2f(something(svg_first_coordinate(attrs, "dx", w), 0.0),
        something(svg_first_coordinate(attrs, "dy", h), 0.0))
end

"""Place the chunk laid out so far by its anchor, and start the next."""
function svg_finish_chunk!(layout::SvgTextLayout)
    reader, ctm = layout.reader, layout.ctm
    width = layout.pen[1] - layout.chunk_start - layout.trailing_space
    shift = layout.chunk_anchor == "middle" ? -width / 2 : layout.chunk_anchor == "end" ? -width : 0.0f0
    laid_out = SvgSubpath[]
    for (subpaths, run_props) in layout.chunk
        isempty(subpaths) && continue
        get(run_props, "visibility", "visible") in ("hidden", "collapse") && continue
        moved = shift == 0 ? subpaths : svg_transformed(subpaths, svg_translation(shift, 0))
        append!(laid_out, moved)
        shape = svg_shape(reader, moved, ctm, run_props, layout.clips, layout.opacity)
        shape === nothing || push!(reader.shapes, shape)
    end
    content = rstrip(String(take!(layout.chunk_text)))
    chunk_origin = layout.chunk_origin
    if chunk_origin !== nothing && !isempty(content)
        origin, run_props = chunk_origin
        if !(get(run_props, "visibility", "visible") in ("hidden", "collapse"))
            current = something(svg_color(get(run_props, "color", "black"), RGBA{Float32}(0, 0, 0, 1)), RGBA{Float32}(0, 0, 0, 1))
            bounds = isempty(laid_out) ? (0.0, 0.0, 0.0, 0.0) : svg_bounds(laid_out)
            fill = svg_read_paint(reader, get(run_props, "fill", "black"), current, bounds, ctm)
            size = svg_length(get(run_props, "font-size", nothing), 16.0; reference=layout.diagonal) * svg_length_scale(ctm)
            anchor = layout.chunk_anchor == "middle" ? :middle : layout.chunk_anchor == "end" ? :end : :start
            push!(reader.texts, SvgText(content, svg_apply(ctm, origin), anchor, Float32(size),
                Float32(atan(ctm.b, ctm.a)), fill,
                layout.opacity * Float32(clamp(svg_fraction(get(run_props, "fill-opacity", nothing), 1.0), 0, 1))))
        end
    end
    layout.chunk_origin = nothing
    empty!(layout.chunk)
end

"""Lay out a run of text in the properties `run_props`, moving the pen."""
function svg_add_text!(layout::SvgTextLayout, raw::AbstractString, run_props::Dict{String,String})
    reader = layout.reader
    preserve = get(run_props, "xml:space", get(layout.attributes, "xml:space", "")) == "preserve"
    text = replace(raw, r"[\r\n\t]" => preserve ? " " : "")
    size = Float32(svg_length(get(run_props, "font-size", nothing), 16.0; reference=layout.diagonal))
    spacing = Float32(svg_length(get(run_props, "letter-spacing", "0"), 0.0))
    bold = svg_bold(get(run_props, "font-weight", "normal"))
    subpaths = SvgSubpath[]
    for char in text
        if char == ' ' && !preserve
            layout.previous_space && continue
            layout.previous_space = true
        else
            layout.previous_space = false
        end
        layout.chunk_origin === nothing && (layout.chunk_origin = (layout.pen, run_props))
        print(layout.chunk_text, char)
        reader.font === nothing && continue
        glyph = svg_glyph(reader.font, char, bold)
        glyph === nothing && continue
        outline, advance = glyph
        pen = layout.pen
        placed = svg_compose(svg_translation(pen[1], pen[2]), svg_scaling(size, size))
        append!(subpaths, svg_transformed(outline, placed))
        layout.pen = pen + Point2f(advance * size + spacing, 0)
        layout.trailing_space = char == ' ' && !preserve ? advance * size + spacing : 0.0f0
    end
    push!(layout.chunk, (subpaths, run_props))
end

"""Lay out the text in `node` and in the spans inside it."""
function svg_walk_text!(layout::SvgTextLayout, node::XML.Node, node_props::Dict{String,String})
    w, h = layout.reader.viewport
    for child in something(XML.children(node), XML.Node[])
        type = XML.nodetype(child)
        if type === XML.Text || type === XML.CData
            svg_add_text!(layout, svg_unescape(something(XML.value(child), "")), node_props)
        elseif type === XML.Element && svg_tag(child) in ("tspan", "a", "textpath")
            child_attributes = svg_attributes(child)
            child_props = svg_properties(layout.reader, svg_tag(child), child_attributes, node_props)
            get(child_props, "display", "") == "none" && continue
            x = svg_first_coordinate(child_attributes, "x", w)
            y = svg_first_coordinate(child_attributes, "y", h)
            if x !== nothing
                svg_finish_chunk!(layout)
                layout.trailing_space = 0.0f0
                layout.pen = Point2f(x, layout.pen[2])
                layout.chunk_start = layout.pen[1]
                layout.chunk_anchor = get(child_props, "text-anchor", "start")
            end
            y === nothing || (layout.pen = Point2f(layout.pen[1], y))
            svg_move_pen!(layout, child_attributes)
            svg_walk_text!(layout, child, child_props)
        end
    end
end
