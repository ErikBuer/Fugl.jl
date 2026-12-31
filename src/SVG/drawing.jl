"""
An affine map as SVG writes one, `matrix(a b c d e f)`: `x' = a x + c y + e`, `y' = b x + d y + f`.
"""
struct SvgAffine
    a::Float64
    b::Float64
    c::Float64
    d::Float64
    e::Float64
    f::Float64
end

const SVG_IDENTITY = SvgAffine(1, 0, 0, 1, 0, 0)

"""
`outer ∘ inner`: `inner` is applied first.
"""
svg_compose(outer::SvgAffine, inner::SvgAffine)::SvgAffine = SvgAffine(
    outer.a * inner.a + outer.c * inner.b,
    outer.b * inner.a + outer.d * inner.b,
    outer.a * inner.c + outer.c * inner.d,
    outer.b * inner.c + outer.d * inner.d,
    outer.a * inner.e + outer.c * inner.f + outer.e,
    outer.b * inner.e + outer.d * inner.f + outer.f)

svg_apply(t::SvgAffine, p::Point2f)::Point2f =
    Point2f(t.a * p[1] + t.c * p[2] + t.e, t.b * p[1] + t.d * p[2] + t.f)

svg_translation(x::Real, y::Real)::SvgAffine = SvgAffine(1, 0, 0, 1, x, y)
svg_scaling(x::Real, y::Real)::SvgAffine = SvgAffine(x, 0, 0, y, 0, 0)

"""
How much `t` scales a length, whatever the direction: the square root of its area scale.
"""
svg_length_scale(t::SvgAffine)::Float64 = sqrt(abs(t.a * t.d - t.b * t.c))

"""
The inverse of `t`; a map that flattens the plane has none, and gives `nothing`.
"""
function svg_inverse(t::SvgAffine)::Union{Nothing,SvgAffine}
    det = t.a * t.d - t.b * t.c
    abs(det) < 1e-12 && return nothing
    a, b, c, d = t.d / det, -t.b / det, -t.c / det, t.a / det
    return SvgAffine(a, b, c, d, -(a * t.e + c * t.f), -(b * t.e + d * t.f))
end

"""
One subpath: `points[1]` is its start, then three points per cubic segment — two controls and the end.
"""
struct SvgSubpath
    points::Vector{Point2f}
    closed::Bool
end

"""
What fills or strokes a shape.
"""
abstract type SvgPaint end

struct SvgColorPaint <: SvgPaint
    color::RGBA{Float32}
end

struct SvgGradientStop
    offset::Float32
    color::RGBA{Float32}
end

"""
A gradient, evaluated at a point of the document by taking it into the gradient's own space
(`from_document`) and reading the stops at the parameter `t` found there. `spread` is `:pad`,
`:reflect` or `:repeat`.
"""
struct SvgLinearGradient <: SvgPaint
    from_document::SvgAffine
    start::Point2f
    stop::Point2f
    stops::Vector{SvgGradientStop}
    spread::Symbol
end

struct SvgRadialGradient <: SvgPaint
    from_document::SvgAffine
    center::Point2f
    radius::Float32
    stops::Vector{SvgGradientStop}
    spread::Symbol
end

"""
Every kind of paint: fields and results hold this rather than the abstract `SvgPaint`, so a call
on one is split over the three at compile time (which `juliac --trim` needs) instead of dispatched.
"""
const AnySvgPaint = Union{SvgColorPaint,SvgLinearGradient,SvgRadialGradient}

"""A clip path: the union of its regions, each subpaths and whether it is read even-odd."""
struct SvgClip
    regions::Vector{Tuple{Vector{SvgSubpath},Bool}}
end

"""
One thing drawn: its subpaths in document pixels, filled and then stroked. `stroke_width` and
`dashes` are in document pixels too, scaled by the transform the shape was drawn under.
"""
struct SvgShape
    subpaths::Vector{SvgSubpath}
    fill::Union{Nothing,AnySvgPaint}
    fill_opacity::Float32
    evenodd::Bool
    stroke::Union{Nothing,AnySvgPaint}
    stroke_opacity::Float32
    stroke_width::Float32
    linecap::Symbol    # :butt, :round, :square
    linejoin::Symbol   # :miter, :round, :bevel
    miter_limit::Float32
    dashes::Vector{Float32}
    dash_offset::Float32
    opacity::Float32
    clips::Vector{SvgClip}
end

"""
One chunk of text as words rather than outlines, for a reader that keeps text editable: its
characters, the point it is anchored at (on the baseline, in document pixels), how it hangs from
that point (`:start`, `:middle`, `:end`), its size and the angle of its baseline [rad] in document
pixels (y down, so a positive angle turns it clockwise as seen), and its fill.
"""
struct SvgText
    content::String
    anchor_point::Point2f
    anchor::Symbol
    size::Float32
    angle::Float32
    fill::Union{Nothing,AnySvgPaint}
    opacity::Float32
end

"""
A document read to be drawn: its size in pixels (CSS pixels, one per point), whether that size was
declared in an absolute unit (`mm`, `cm`, `in`, `pt`, `pc` — a size on paper rather than on a
screen), what is drawn, and its text. Text is among the shapes, as glyph outlines, only when the
document was read with a font.
"""
struct SvgDrawing
    width::Float32
    height::Float32
    physical_size::Bool
    shapes::Vector{SvgShape}
    texts::Vector{SvgText}
end

# ── Numbers, lengths and colours ─────────────────────────────────────────────

const SVG_NUMBER = r"[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?"

svg_numbers(s::AbstractString)::Vector{Float64} = Float64[parse(Float64, m.match) for m in eachmatch(SVG_NUMBER, s)]

"""
CSS pixels per unit.
"""
const SVG_UNIT_PIXELS = Dict{String,Float64}(
    "" => 1, "px" => 1, "pt" => 96 / 72, "pc" => 16, "mm" => 96 / 25.4, "cm" => 96 / 2.54,
    "in" => 96, "em" => 16, "ex" => 8)

"""
A length in pixels, `default` when there is none. A percentage is of `reference` (the viewport's
width, height or diagonal as the attribute calls for).
"""
function svg_length(s::Union{Nothing,AbstractString}, default::Float64; reference::Float64=100.0)::Float64
    s === nothing && return default
    m = match(r"^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)\s*([a-zA-Z%]*)", s)
    m === nothing && return default
    value = parse(Float64, m[1])
    unit = lowercase(m[2])
    unit == "%" && return value / 100 * reference
    return value * get(SVG_UNIT_PIXELS, unit, 1.0)
end

"""
An offset or opacity: a number, or a percentage of one.
"""
function svg_fraction(s::Union{Nothing,AbstractString}, default::Float64)::Float64
    s === nothing && return default
    m = match(r"^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)\s*(%?)", s)
    m === nothing && return default
    value = parse(Float64, m[1])
    return isempty(m[2]) ? value : value / 100
end

"""
The CSS named colours, as `name rrggbb` pairs.
"""
const SVG_NAMED_COLORS = let table = Dict{String,RGBA{Float32}}()
    words = split("""
        aliceblue f0f8ff antiquewhite faebd7 aqua 00ffff aquamarine 7fffd4 azure f0ffff beige f5f5dc
        bisque ffe4c4 black 000000 blanchedalmond ffebcd blue 0000ff blueviolet 8a2be2 brown a52a2a
        burlywood deb887 cadetblue 5f9ea0 chartreuse 7fff00 chocolate d2691e coral ff7f50
        cornflowerblue 6495ed cornsilk fff8dc crimson dc143c cyan 00ffff darkblue 00008b
        darkcyan 008b8b darkgoldenrod b8860b darkgray a9a9a9 darkgreen 006400 darkgrey a9a9a9
        darkkhaki bdb76b darkmagenta 8b008b darkolivegreen 556b2f darkorange ff8c00 darkorchid 9932cc
        darkred 8b0000 darksalmon e9967a darkseagreen 8fbc8f darkslateblue 483d8b darkslategray 2f4f4f
        darkslategrey 2f4f4f darkturquoise 00ced1 darkviolet 9400d3 deeppink ff1493 deepskyblue 00bfff
        dimgray 696969 dimgrey 696969 dodgerblue 1e90ff firebrick b22222 floralwhite fffaf0
        forestgreen 228b22 fuchsia ff00ff gainsboro dcdcdc ghostwhite f8f8ff gold ffd700
        goldenrod daa520 gray 808080 green 008000 greenyellow adff2f grey 808080 honeydew f0fff0
        hotpink ff69b4 indianred cd5c5c indigo 4b0082 ivory fffff0 khaki f0e68c lavender e6e6fa
        lavenderblush fff0f5 lawngreen 7cfc00 lemonchiffon fffacd lightblue add8e6 lightcoral f08080
        lightcyan e0ffff lightgoldenrodyellow fafad2 lightgray d3d3d3 lightgreen 90ee90 lightgrey d3d3d3
        lightpink ffb6c1 lightsalmon ffa07a lightseagreen 20b2aa lightskyblue 87cefa
        lightslategray 778899 lightslategrey 778899 lightsteelblue b0c4de lightyellow ffffe0
        lime 00ff00 limegreen 32cd32 linen faf0e6 magenta ff00ff maroon 800000
        mediumaquamarine 66cdaa mediumblue 0000cd mediumorchid ba55d3 mediumpurple 9370db
        mediumseagreen 3cb371 mediumslateblue 7b68ee mediumspringgreen 00fa9a mediumturquoise 48d1cc
        mediumvioletred c71585 midnightblue 191970 mintcream f5fffa mistyrose ffe4e1 moccasin ffe4b5
        navajowhite ffdead navy 000080 oldlace fdf5e6 olive 808000 olivedrab 6b8e23 orange ffa500
        orangered ff4500 orchid da70d6 palegoldenrod eee8aa palegreen 98fb98 paleturquoise afeeee
        palevioletred db7093 papayawhip ffefd5 peachpuff ffdab9 peru cd853f pink ffc0cb plum dda0dd
        powderblue b0e0e6 purple 800080 rebeccapurple 663399 red ff0000 rosybrown bc8f8f
        royalblue 4169e1 saddlebrown 8b4513 salmon fa8072 sandybrown f4a460 seagreen 2e8b57
        seashell fff5ee sienna a0522d silver c0c0c0 skyblue 87ceeb slateblue 6a5acd slategray 708090
        slategrey 708090 snow fffafa springgreen 00ff7f steelblue 4682b4 tan d2b48c teal 008080
        thistle d8bfd8 tomato ff6347 turquoise 40e0d0 violet ee82ee wheat f5deb3 white ffffff
        whitesmoke f5f5f5 yellow ffff00 yellowgreen 9acd32""")
    for k in 1:2:length(words)
        hex = words[k+1]
        table[words[k]] = RGBA{Float32}((parse(Int, hex[i:(i+1)]; base=16) / 255 for i in (1, 3, 5))..., 1)
    end
    table["transparent"] = RGBA{Float32}(0, 0, 0, 0)
    table
end

"""
A CSS colour — `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`, `rgb(…)`/`rgba(…)` (numbers or
percentages), a name, or `currentColor` — or `nothing` when `s` is none of them.
"""
function svg_color(s::AbstractString, current::RGBA{Float32})::Union{Nothing,RGBA{Float32}}
    s = lowercase(strip(s))
    s == "currentcolor" && return current
    if startswith(s, '#')
        hex = s[2:end]
        all(isxdigit, hex) || return nothing
        digits = length(hex) in (3, 4) ? join(string(c, c) for c in hex) : hex
        length(digits) in (6, 8) || return nothing
        hex_channel(i) = parse(Int, digits[i:(i+1)]; base=16) / 255
        return RGBA{Float32}(hex_channel(1), hex_channel(3), hex_channel(5), length(digits) == 8 ? hex_channel(7) : 1)
    end
    m = match(r"^rgba?\(([^)]*)\)$", s)
    if m !== nothing
        parts = split(m[1], r"[\s,/]+"; keepempty=false)
        length(parts) >= 3 || return nothing
        channel(p) = endswith(p, '%') ? svg_fraction(p, 0.0) : svg_length(p, 0.0) / 255
        alpha = length(parts) >= 4 ? svg_fraction(parts[4], 1.0) : 1.0
        return RGBA{Float32}(clamp.((channel(parts[1]), channel(parts[2]), channel(parts[3]), alpha), 0, 1)...)
    end
    return get(SVG_NAMED_COLORS, s, nothing)
end

# ── Style ────────────────────────────────────────────────────────────────────

"""
The properties an element passes to its children; everything else is the element's own.
"""
const SVG_INHERITED_PROPERTIES = Set([
    "fill", "fill-opacity", "fill-rule", "stroke", "stroke-width", "stroke-opacity", "stroke-linecap",
    "stroke-linejoin", "stroke-miterlimit", "stroke-dasharray", "stroke-dashoffset", "clip-rule",
    "color", "font-size", "font-weight", "font-family", "font-style", "text-anchor", "visibility",
    "letter-spacing", "xml:space"])

"""
The properties read from presentation attributes as well as from CSS.
"""
const SVG_PRESENTATION_ATTRIBUTES = union(SVG_INHERITED_PROPERTIES,
    Set(["opacity", "display", "clip-path", "stop-color", "stop-opacity"]))

"""
One CSS rule of a `<style>` element: a simple selector, its specificity, its declarations.
"""
struct SvgCssRule
    tag::String          # "" when any
    classes::Vector{String}
    id::String           # "" when any
    specificity::Int
    order::Int
    declarations::Vector{Pair{String,String}}
end

"""
`a: b; c: d` as pairs, names lowercased.
"""
function svg_declarations(s::AbstractString)::Vector{Pair{String,String}}
    out = Pair{String,String}[]
    for part in split(s, ';')
        k = findfirst(':', part)
        k === nothing && continue
        name = lowercase(strip(part[1:prevind(part, k)]))
        value = strip(replace(part[nextind(part, k):end], r"!important"i => ""))
        isempty(name) || push!(out, name => value)
    end
    return out
end

"""
The rules of a style sheet whose selectors are simple (`tag`, `.class`, `#id`, `tag.class`, `*`, and
lists of them); a rule with a combinator or a pseudo-class is passed over.
"""
function svg_css_rules!(rules::Vector{SvgCssRule}, sheet::AbstractString)
    sheet = replace(sheet, r"/\*.*?\*/"s => "")
    for m in eachmatch(r"([^{}]+)\{([^}]*)\}", sheet)
        declarations = svg_declarations(m[2])
        for selector in split(m[1], ',')
            selector = strip(selector)
            occursin(r"^[A-Za-z0-9_\-*]*(?:[.#][A-Za-z0-9_\-]+)*$", selector) || continue
            isempty(selector) && continue
            tag = something(match(r"^[A-Za-z0-9_\-]*", selector)).match
            classes = String[c[1] for c in eachmatch(r"\.([A-Za-z0-9_\-]+)", selector)]
            id_match = match(r"#([A-Za-z0-9_\-]+)", selector)
            id = id_match === nothing ? "" : String(id_match[1])
            specificity = (isempty(id) ? 0 : 100) + 10 * length(classes) + (isempty(tag) ? 0 : 1)
            push!(rules, SvgCssRule(lowercase(tag), classes, id, specificity, length(rules), declarations))
        end
    end
    return rules
end

# ── Reading ──────────────────────────────────────────────────────────────────

"""
What reading one document keeps: its elements by id, its style sheet, its size, what is drawn.
"""
struct SvgReader
    ids::Dict{String,XML.Node}
    rules::Vector{SvgCssRule}
    viewport::Tuple{Float64,Float64}   # (width, height) of the user space, for percentages
    font::Union{Nothing,String}        # The font file text is outlined in; `nothing` outlines none.
    shapes::Vector{SvgShape}
    texts::Vector{SvgText}
end

"""
An element's tag without its namespace prefix, lowercased; `""` for anything not an element.
"""
function svg_tag(node::XML.Node)::String
    XML.nodetype(node) === XML.Element || return ""
    tag = lowercase(something(XML.tag(node), ""))
    return String(last(split(tag, ':')))
end

function svg_attributes(node::XML.Node)::Dict{String,String}
    out = Dict{String,String}()
    attributes = XML.attributes(node)
    attributes === nothing && return out
    for (k, v) in attributes
        out[string(k)] = svg_unescape(string(v))
    end
    return out
end

"""
XML's five entities and character references, as XML.jl leaves them in place.
"""
function svg_unescape(s::AbstractString)::String
    occursin('&', s) || return String(s)
    s = replace(s, r"&#x([0-9a-fA-F]+);" => m -> string(Char(parse(UInt32, m[4:(end-1)]; base=16))))
    s = replace(s, r"&#([0-9]+);" => m -> string(Char(parse(UInt32, m[3:(end-1)]))))
    return replace(s, "&lt;" => "<", "&gt;" => ">", "&quot;" => "\"", "&apos;" => "'", "&amp;" => "&")
end

"""
Every element's text content, joined.
"""
function svg_text_content(node::XML.Node)::String
    type = XML.nodetype(node)
    (type === XML.Text || type === XML.CData) && return svg_unescape(something(XML.value(node), ""))
    children = XML.children(node)
    children === nothing && return ""
    # For `juliac --trim`: a generator over this recursion is inferred `Any`, so `join` on it is
    # dispatched at run time. A loop with each piece typed is not.
    out = IOBuffer()
    for child in children
        text::String = svg_text_content(child)
        write(out, text)
    end
    return String(take!(out))
end

function svg_index!(reader::SvgReader, node::XML.Node)
    XML.nodetype(node) === XML.Element || return
    attributes = svg_attributes(node)
    haskey(attributes, "id") && (reader.ids[attributes["id"]] = node)
    svg_tag(node) == "style" && svg_css_rules!(reader.rules, svg_text_content(node))
    for child in something(XML.children(node), XML.Node[])
        svg_index!(reader, child)
    end
end

"""
The element's computed properties: the inherited ones from `parent`, then its presentation
attributes, then the style sheet's rules by specificity, then its `style` attribute — `inherit`
taking the parent's value at each step.
"""
function svg_properties(reader::SvgReader, tag::String, attributes::Dict{String,String},
    parent::Dict{String,String})::Dict{String,String}
    props = Dict{String,String}(k => v for (k, v) in parent if k in SVG_INHERITED_PROPERTIES)
    function set!(name, value)
        if value == "inherit"
            haskey(parent, name) ? (props[name] = parent[name]) : delete!(props, name)
        else
            props[name] = value
        end
    end
    for (name, value) in attributes
        name in SVG_PRESENTATION_ATTRIBUTES && set!(name, strip(value))
    end
    classes = split(get(attributes, "class", ""))
    id = get(attributes, "id", "")
    matching = filter(reader.rules) do rule
        (isempty(rule.tag) || rule.tag == "*" || rule.tag == tag) &&
            (isempty(rule.id) || rule.id == id) && all(c -> c in classes, rule.classes)
    end
    for rule in sort(matching; by=r -> (r.specificity, r.order))
        foreach(((name, value),) -> set!(name, value), rule.declarations)
    end
    foreach(((name, value),) -> set!(name, value), svg_declarations(get(attributes, "style", "")))
    return props
end

"""
The transform attribute's maps, composed left to right as SVG reads them.
"""
function svg_transform(s::AbstractString)::SvgAffine
    t = SVG_IDENTITY
    for m in eachmatch(r"(matrix|translate|scale|rotate|skewX|skewY)\s*\(([^)]*)\)", s)
        v = svg_numbers(m[2])
        isempty(v) && continue
        next = if m[1] == "matrix"
            length(v) >= 6 ? SvgAffine(v[1], v[2], v[3], v[4], v[5], v[6]) : SVG_IDENTITY
        elseif m[1] == "translate"
            svg_translation(v[1], length(v) >= 2 ? v[2] : 0.0)
        elseif m[1] == "scale"
            svg_scaling(v[1], length(v) >= 2 ? v[2] : v[1])
        elseif m[1] == "rotate"
            a = deg2rad(v[1])
            turn = SvgAffine(cos(a), sin(a), -sin(a), cos(a), 0, 0)
            length(v) >= 3 ? svg_compose(svg_translation(v[2], v[3]), svg_compose(turn, svg_translation(-v[2], -v[3]))) : turn
        elseif m[1] == "skewX"
            SvgAffine(1, 0, tan(deg2rad(v[1])), 1, 0, 0)
        else
            SvgAffine(1, tan(deg2rad(v[1])), 0, 1, 0, 0)
        end
        t = svg_compose(t, next)
    end
    return t
end

"""
The map from a `viewBox` of `width` × `height` pixels onto a viewport, as `preserveAspectRatio` says —
`xMidYMid meet` unless it says otherwise.
"""
function svg_viewbox_transform(viewbox::Vector{Float64}, width::Float64, height::Float64,
    aspect::AbstractString)::SvgAffine
    (length(viewbox) == 4 && viewbox[3] > 0 && viewbox[4] > 0) || return SVG_IDENTITY
    vx, vy, vw, vh = viewbox
    sx, sy = width / vw, height / vh
    words = split(aspect)
    align = isempty(words) ? "xmidymid" : lowercase(words[1])
    align == "none" && return svg_compose(svg_scaling(sx, sy), svg_translation(-vx, -vy))
    s = (length(words) >= 2 && lowercase(words[2]) == "slice") ? max(sx, sy) : min(sx, sy)
    fraction(axis) = occursin(axis * "min", align) ? 0.0 : occursin(axis * "max", align) ? 1.0 : 0.5
    tx = (width - vw * s) * fraction("x")
    ty = (height - vh * s) * fraction("y")
    return svg_compose(svg_translation(tx, ty), svg_compose(svg_scaling(s, s), svg_translation(-vx, -vy)))
end

"""The element `url(#id)` names, if this document has it."""
function svg_referenced(reader::SvgReader, value::AbstractString)::Union{Nothing,XML.Node}
    m = match(r"url\(\s*['\"]?#([^)'\"]+)['\"]?\s*\)", value)
    m === nothing && return nothing
    return get(reader.ids, m[1], nothing)
end

"""The element an `href` or `xlink:href` names."""
function svg_href(reader::SvgReader, attributes::Dict{String,String})::Union{Nothing,XML.Node}
    href = get(attributes, "href", get(attributes, "xlink:href", ""))
    startswith(href, '#') || return nothing
    return get(reader.ids, href[2:end], nothing)
end

"""
The document tree under `node`. XML's own conversion maps its constructor over the children, a
call `juliac --trim` cannot compile.
"""
function svg_xml_tree(node::XML.LazyNode)::XML.Node
    children = XML.children(node)
    return XML.Node(node.nodetype, node.tag, node.attributes, node.value,
        isempty(children) ? nothing : XML.Node[svg_xml_tree(child) for child in children])
end

"""
Read an SVG document from its text. Throws when the text is not XML or has no `<svg>` element;
what it cannot draw it leaves out. Text is drawn in `font` (a font file's path), whatever family the
document names; without one it is left out of the shapes and kept only as `SvgText`.
"""
function read_svg(text::AbstractString; font::Union{Nothing,AbstractString}=nothing)::SvgDrawing
    root = svg_xml_tree(XML.LazyNode(parse(text, XML.Raw)))
    svg = nothing
    for node in something(XML.children(root), XML.Node[])
        svg_tag(node) == "svg" && (svg=node; break)
    end
    svg === nothing && error("no <svg> element")
    attributes = svg_attributes(svg)
    viewbox = svg_numbers(get(attributes, "viewBox", ""))
    has_viewbox = length(viewbox) == 4 && viewbox[3] > 0 && viewbox[4] > 0
    # A size missing, or a percentage of a viewport that does not exist yet, is the viewBox's.
    width = svg_length(occursin('%', get(attributes, "width", "%")) ? nothing : attributes["width"],
        has_viewbox ? viewbox[3] : 300.0)
    height = svg_length(occursin('%', get(attributes, "height", "%")) ? nothing : attributes["height"],
        has_viewbox ? viewbox[4] : 150.0)
    viewport = has_viewbox ? (viewbox[3], viewbox[4]) : (width, height)
    reader = SvgReader(Dict{String,XML.Node}(), SvgCssRule[], viewport, font === nothing ? nothing : String(font),
        SvgShape[], SvgText[])
    svg_index!(reader, svg)
    to_document = svg_viewbox_transform(viewbox, width, height, get(attributes, "preserveAspectRatio", ""))
    props = svg_properties(reader, "svg", attributes, Dict{String,String}())
    for child in something(XML.children(svg), XML.Node[])
        svg_collect!(reader, child, to_document, props, SvgClip[], 1.0f0, 0)
    end
    physical_unit(name) = lowercase(strip(match(r"[a-zA-Z%]*\s*$", get(attributes, name, "")).match)) in
        ("mm", "cm", "in", "pt", "pc")
    physical = physical_unit("width") && physical_unit("height")
    return SvgDrawing(Float32(width), Float32(height), physical, reader.shapes, reader.texts)
end

"""
Elements that define rather than draw, and anything else not drawn where it stands.
"""
const SVG_UNDRAWN_TAGS = Set(["defs", "symbol", "clippath", "mask", "lineargradient", "radialgradient",
    "pattern", "marker", "style", "title", "desc", "metadata", "namedview", "script", "filter", "image",
    "foreignobject"])

"""
How deep `use` may nest before a document is taken to refer to itself.
"""
const SVG_MAX_DEPTH = 32

function svg_collect!(reader::SvgReader, node::XML.Node, ctm::SvgAffine, parent::Dict{String,String},
    clips::Vector{SvgClip}, opacity::Float32, depth::Int)
    tag = svg_tag(node)
    (isempty(tag) || tag in SVG_UNDRAWN_TAGS || depth > SVG_MAX_DEPTH) && return
    attributes = svg_attributes(node)
    props = svg_properties(reader, tag, attributes, parent)
    get(props, "display", "") == "none" && return
    ctm = svg_compose(ctm, svg_transform(get(attributes, "transform", "")))
    opacity *= Float32(clamp(svg_fraction(get(props, "opacity", nothing), 1.0), 0, 1))
    clip_reference = svg_referenced(reader, get(props, "clip-path", ""))
    if clip_reference !== nothing
        clips = [clips; svg_clip(reader, clip_reference, ctm, depth)]
    end

    if tag in ("g", "a", "switch", "svg")
        if tag == "svg"  # Nested: its own viewport, at x, y.
            x = svg_length(get(attributes, "x", nothing), 0.0)
            y = svg_length(get(attributes, "y", nothing), 0.0)
            w = svg_length(get(attributes, "width", nothing), reader.viewport[1]; reference=reader.viewport[1])
            h = svg_length(get(attributes, "height", nothing), reader.viewport[2]; reference=reader.viewport[2])
            box = svg_viewbox_transform(svg_numbers(get(attributes, "viewBox", "")), w, h,
                get(attributes, "preserveAspectRatio", ""))
            ctm = svg_compose(ctm, svg_compose(svg_translation(x, y), box))
        end
        for child in something(XML.children(node), XML.Node[])
            svg_collect!(reader, child, ctm, props, clips, opacity, depth + 1)
        end
    elseif tag == "use"
        target = svg_href(reader, attributes)
        target === nothing && return
        x = svg_length(get(attributes, "x", nothing), 0.0; reference=reader.viewport[1])
        y = svg_length(get(attributes, "y", nothing), 0.0; reference=reader.viewport[2])
        ctm = svg_compose(ctm, svg_translation(x, y))
        if svg_tag(target) == "symbol"
            for child in something(XML.children(target), XML.Node[])
                svg_collect!(reader, child, ctm, props, clips, opacity, depth + 1)
            end
        else
            svg_collect!(reader, target, ctm, props, clips, opacity, depth + 1)
        end
    elseif tag == "text"
        svg_collect_text!(reader, node, attributes, ctm, props, clips, opacity)
    else
        subpaths = svg_element_subpaths(tag, attributes, reader.viewport)
        isempty(subpaths) && return
        get(props, "visibility", "visible") in ("hidden", "collapse") && return
        shape = svg_shape(reader, subpaths, ctm, props, clips, opacity)
        shape === nothing || push!(reader.shapes, shape)
    end
end

"""A clip path as it applies to an element drawn under `ctm`."""
function svg_clip(reader::SvgReader, clip::XML.Node, ctm::SvgAffine, depth::Int)::SvgClip
    attributes = svg_attributes(clip)
    ctm = svg_compose(ctm, svg_transform(get(attributes, "transform", "")))
    regions = Tuple{Vector{SvgSubpath},Bool}[]
    props = svg_properties(reader, "clippath", attributes, Dict{String,String}())
    for child in something(XML.children(clip), XML.Node[])
        svg_clip_regions!(regions, reader, child, ctm, props, depth + 1)
    end
    return SvgClip(regions)
end

"""Add to `regions` what `node`, a member of a clip path, covers."""
function svg_clip_regions!(regions::Vector{Tuple{Vector{SvgSubpath},Bool}}, reader::SvgReader,
    node::XML.Node, ctm::SvgAffine, parent::Dict{String,String}, depth::Int)
    tag = svg_tag(node)
    (isempty(tag) || depth > SVG_MAX_DEPTH) && return
    node_attributes = svg_attributes(node)
    node_props = svg_properties(reader, tag, node_attributes, parent)
    get(node_props, "display", "") == "none" && return
    node_ctm = svg_compose(ctm, svg_transform(get(node_attributes, "transform", "")))
    if tag == "use"
        target = svg_href(reader, node_attributes)
        target === nothing || svg_clip_regions!(regions, reader, target, node_ctm, node_props, depth + 1)
        return
    end
    subpaths = svg_element_subpaths(tag, node_attributes, reader.viewport)
    isempty(subpaths) && return
    push!(regions, (svg_transformed(subpaths, node_ctm), get(node_props, "clip-rule", "nonzero") == "evenodd"))
    return
end

svg_transformed(subpaths::Vector{SvgSubpath}, t::SvgAffine)::Vector{SvgSubpath} =
    [SvgSubpath([svg_apply(t, p) for p in s.points], s.closed) for s in subpaths]

"""The bounding box of the subpaths' points, control points included: `(xmin, ymin, xmax, ymax)`."""
function svg_bounds(subpaths::Vector{SvgSubpath})::NTuple{4,Float64}
    xmin = ymin = Inf
    xmax = ymax = -Inf
    for s in subpaths, p in s.points
        xmin = min(xmin, p[1])
        xmax = max(xmax, p[1])
        ymin = min(ymin, p[2])
        ymax = max(ymax, p[2])
    end
    return (xmin, ymin, xmax, ymax)
end

"""
The shape `subpaths` (in user space) are drawn as under `props`, or `nothing` when they are
neither filled nor stroked.
"""
function svg_shape(reader::SvgReader, subpaths::Vector{SvgSubpath}, ctm::SvgAffine, props::Dict{String,String},
    clips::Vector{SvgClip}, opacity::Float32)::Union{Nothing,SvgShape}
    current = something(svg_color(get(props, "color", "black"), RGBA{Float32}(0, 0, 0, 1)), RGBA{Float32}(0, 0, 0, 1))
    bounds = svg_bounds(subpaths)
    fill = svg_read_paint(reader, get(props, "fill", "black"), current, bounds, ctm)
    stroke = svg_read_paint(reader, get(props, "stroke", "none"), current, bounds, ctm)
    diagonal = sqrt((reader.viewport[1]^2 + reader.viewport[2]^2) / 2)
    stroke_width = svg_length(get(props, "stroke-width", nothing), 1.0; reference=diagonal)
    stroke_width <= 0 && (stroke = nothing)
    (fill === nothing && stroke === nothing) && return nothing
    scale = svg_length_scale(ctm)
    dashes = Float32[svg_length(d, 0.0; reference=diagonal) * scale
                     for d in split(get(props, "stroke-dasharray", "none"), r"[\s,]+"; keepempty=false) if d != "none"]
    (any(<(0), dashes) || sum(dashes; init=0.0f0) <= 0) && empty!(dashes)
    isodd(length(dashes)) && (dashes = [dashes; dashes])
    linecap = Symbol(get(props, "stroke-linecap", "butt"))
    linejoin = Symbol(get(props, "stroke-linejoin", "miter"))
    return SvgShape(svg_transformed(subpaths, ctm),
        fill, Float32(clamp(svg_fraction(get(props, "fill-opacity", nothing), 1.0), 0, 1)),
        get(props, "fill-rule", "nonzero") == "evenodd",
        stroke, Float32(clamp(svg_fraction(get(props, "stroke-opacity", nothing), 1.0), 0, 1)),
        Float32(stroke_width * scale),
        linecap in (:butt, :round, :square) ? linecap : :butt,
        linejoin in (:miter, :round, :bevel) ? linejoin : (linejoin === Symbol("miter-clip") ? :miter : :round),
        Float32(max(1.0, svg_length(get(props, "stroke-miterlimit", nothing), 4.0))),
        dashes, Float32(svg_length(get(props, "stroke-dashoffset", nothing), 0.0) * scale),
        opacity, clips)
end

"""
A `fill` or `stroke` value as paint: `none`, a colour, or a gradient by `url(#id)` (its fallback
colour when the document has no such gradient). `bounds` is the shape's box in user space, which a
gradient in `objectBoundingBox` units is laid over.
"""
function svg_read_paint(reader::SvgReader, value::AbstractString, current::RGBA{Float32},
    bounds::NTuple{4,Float64}, ctm::SvgAffine)::Union{Nothing,AnySvgPaint}
    value = strip(value)
    (isempty(value) || value == "none") && return nothing
    if startswith(value, "url(")
        target = svg_referenced(reader, value)
        if target !== nothing && svg_tag(target) in ("lineargradient", "radialgradient")
            return svg_gradient(reader, target, bounds, ctm)
        end
        fallback = strip(replace(value, r"^url\([^)]*\)" => ""))
        return isempty(fallback) ? nothing : svg_read_paint(reader, fallback, current, bounds, ctm)
    end
    color = svg_color(value, current)
    return color === nothing ? nothing : SvgColorPaint(color)
end

"""
A gradient element as paint: attributes it does not set taken from the gradient its `href` names,
and its stops from the first of them that has any.
"""
function svg_gradient(reader::SvgReader, node::XML.Node, bounds::NTuple{4,Float64}, ctm::SvgAffine)::Union{Nothing,AnySvgPaint}
    attributes = Dict{String,String}()
    stops = SvgGradientStop[]
    chain = node
    for _ in 1:SVG_MAX_DEPTH
        chain_attributes = svg_attributes(chain)
        for (k, v) in chain_attributes
            haskey(attributes, k) || (attributes[k] = v)
        end
        if isempty(stops)
            for child in something(XML.children(chain), XML.Node[])
                svg_tag(child) == "stop" || continue
                stop_attributes = svg_attributes(child)
                stop_props = svg_properties(reader, "stop", stop_attributes, Dict{String,String}())
                offset = Float32(clamp(svg_fraction(get(stop_attributes, "offset", nothing), 0.0), 0, 1))
                isempty(stops) || (offset = max(offset, last(stops).offset))
                color = something(svg_color(get(stop_props, "stop-color", "black"), RGBA{Float32}(0, 0, 0, 1)),
                    RGBA{Float32}(0, 0, 0, 1))
                alpha = color.alpha * Float32(clamp(svg_fraction(get(stop_props, "stop-opacity", nothing), 1.0), 0, 1))
                push!(stops, SvgGradientStop(offset, RGBA{Float32}(color.r, color.g, color.b, alpha)))
            end
        end
        next = svg_href(reader, chain_attributes)
        (next === nothing || next === chain) && break
        chain = next
    end
    isempty(stops) && return nothing
    length(stops) == 1 && return SvgColorPaint(stops[1].color)

    on_box = get(attributes, "gradientUnits", "objectBoundingBox") != "userSpaceOnUse"
    to_user = if on_box
        xmin, ymin, xmax, ymax = bounds
        (xmax > xmin && ymax > ymin) || return SvgColorPaint(last(stops).color)
        SvgAffine(xmax - xmin, 0, 0, ymax - ymin, xmin, ymin)
    else
        SVG_IDENTITY
    end
    to_document = svg_compose(ctm, svg_compose(to_user, svg_transform(get(attributes, "gradientTransform", ""))))
    from_document = svg_inverse(to_document)
    from_document === nothing && return SvgColorPaint(last(stops).color)
    spread = Symbol(get(attributes, "spreadMethod", "pad"))
    spread in (:pad, :reflect, :repeat) || (spread = :pad)
    w, h = on_box ? (1.0, 1.0) : reader.viewport
    coordinate(name, default, reference) = Float32(on_box && !occursin('%', get(attributes, name, "")) ?
                                                   svg_fraction(get(attributes, name, nothing), default) :
                                                   svg_length(get(attributes, name, nothing), default * reference; reference=reference))
    if svg_tag(node) == "lineargradient"
        start = Point2f(coordinate("x1", 0.0, w), coordinate("y1", 0.0, h))
        stop = Point2f(coordinate("x2", 1.0, w), coordinate("y2", 0.0, h))
        return SvgLinearGradient(from_document, start, stop, stops, spread)
    end
    center = Point2f(coordinate("cx", 0.5, w), coordinate("cy", 0.5, h))
    radius = coordinate("r", 0.5, sqrt((w^2 + h^2) / 2))
    radius > 0 || return SvgColorPaint(last(stops).color)
    return SvgRadialGradient(from_document, center, radius, stops, spread)
end
