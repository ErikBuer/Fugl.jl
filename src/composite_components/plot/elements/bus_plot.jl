# BusPlotElement: a row of values over time, drawn as a logic analyser draws a bus.
#
# Each value holds from its start to its end and is drawn as a long hexagon between two levels — the
# two lines cross where one value gives way to the next — with the value's text in the middle. The
# outline is geometry in *data* space, built once and drawn from a cached buffer like a stem plot's, so
# a pan or a zoom costs nothing; the text is placed per frame, and only where it fits between the
# crossings at the current zoom. That is what makes a long bus readable at every scale: zoomed out it
# is a band of crossings, zoomed in each value says what it is.
struct BusPlotElement <: AbstractPlotElement
    x_starts::Vector{Float32}       # Where each value begins, ascending
    x_ends::Vector{Float32}         # Where each value ends; x_ends[i] <= x_starts[i+1]
    texts::Vector{String}           # What each value reads as
    y_low::Float32
    y_high::Float32
    color::Vec4{Float32}            # The outline
    width::Float32                  # The outline's width, as a line plot's
    text_color::Vec4{Float32}
    text_size_points::Float32
    min_text_size_points::Float32   # How far a text may shrink to fit its value before it is left out
    segment_points::Vector{Point2f} # The outline as 2-point segments, back to back (`bus_outline_segments`)
    geometry_key::UInt              # Identifies the outline for the GPU buffer cache
    label::String
    muted::Bool
    hovered::Bool
end

"""
    bus_outline_segments(x_starts, x_ends, y_low, y_high, slant) -> Vector{Point2f}

Each value's hexagon as six 2-point segments: from the middle level up and down to the two lines,
along them, and back to the middle — so neighbouring values meet in a crossing. `slant` is how far
along x each crossing leans, held to a quarter of the value so a short one is still a hexagon.
"""
function bus_outline_segments(x_starts::Vector{Float32}, x_ends::Vector{Float32},
    y_low::Float32, y_high::Float32, slant::Float32)::Vector{Point2f}
    middle = (y_low + y_high) / 2.0f0
    points = Vector{Point2f}(undef, 12 * length(x_starts))
    for i in eachindex(x_starts)
        a, b = x_starts[i], x_ends[i]
        s = min(slant, (b - a) / 4.0f0)
        k = 12 * (i - 1)
        points[k+1], points[k+2] = Point2f(a, middle), Point2f(a + s, y_high)
        points[k+3], points[k+4] = Point2f(a + s, y_high), Point2f(b - s, y_high)
        points[k+5], points[k+6] = Point2f(b - s, y_high), Point2f(b, middle)
        points[k+7], points[k+8] = Point2f(a, middle), Point2f(a + s, y_low)
        points[k+9], points[k+10] = Point2f(a + s, y_low), Point2f(b - s, y_low)
        points[k+11], points[k+12] = Point2f(b - s, y_low), Point2f(b, middle)
    end
    return points
end

"""
    BusPlotElement(x_starts, x_ends, texts; y_low=0, y_high=1, slant, color, width=1.5,
                   text_color, text_size_points=12, min_text_size_points=text_size_points,
                   label="", muted=false)

A bus: value `i` holds from `x_starts[i]` to `x_ends[i]` and reads as `texts[i]`. The values must be in
order and must not overlap; a gap between two is drawn as nothing. `slant` is how far each crossing
leans along x, in data units; it defaults to a twentieth of the narrowest value. A text too wide for
its value at `text_size_points` is drawn smaller, down to `min_text_size_points` — so a dense bus still
reads, in smaller type, before values start going blank.
"""
function BusPlotElement(x_starts::AbstractVector{<:Real}, x_ends::AbstractVector{<:Real},
    texts::AbstractVector{<:AbstractString};
    y_low::Real=0.0f0,
    y_high::Real=1.0f0,
    slant::Union{Nothing,Real}=nothing,
    color::Vec4{Float32}=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 1.0f0),
    width::Real=1.5f0,
    text_color::Vec4{Float32}=color,
    text_size_points::Real=12.0f0,
    min_text_size_points::Real=text_size_points,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)
    length(x_starts) == length(x_ends) == length(texts) ||
        throw(ArgumentError("a bus needs a start, an end and a text for every value"))
    starts, ends = Vector{Float32}(x_starts), Vector{Float32}(x_ends)
    lean = slant === nothing ? (isempty(starts) ? 0.0f0 : minimum(ends .- starts) / 20.0f0) : Float32(slant)
    points = bus_outline_segments(starts, ends, Float32(y_low), Float32(y_high), lean)
    key = hash((:bus, starts, ends, Float32(y_low), Float32(y_high), lean))
    return BusPlotElement(starts, ends, Vector{String}(texts), Float32(y_low), Float32(y_high), color,
        Float32(width), text_color, Float32(text_size_points), Float32(min(min_text_size_points, text_size_points)),
        points, key, label, muted, hovered)
end

BusPlotElement(elem::BusPlotElement; color=elem.color, width=elem.width, text_color=elem.text_color,
    text_size_points=elem.text_size_points, min_text_size_points=elem.min_text_size_points, label=elem.label,
    muted=elem.muted, hovered=elem.hovered) =
    BusPlotElement(elem.x_starts, elem.x_ends, elem.texts, elem.y_low, elem.y_high, color, width, text_color,
        text_size_points, min_text_size_points, elem.segment_points, elem.geometry_key, label, muted, hovered)

toggle_mute(elem::BusPlotElement) = BusPlotElement(elem; muted=(!elem.muted))
toggle_hover(elem::BusPlotElement) = BusPlotElement(elem; hovered=(!elem.hovered))

function get_element_bounds(element::BusPlotElement)::Tuple{Float32,Float32,Float32,Float32}
    isempty(element.x_starts) && return (NaN32, NaN32, NaN32, NaN32)
    return (first(element.x_starts), last(element.x_ends), element.y_low, element.y_high)
end

"""Space kept between a value's text and the crossings either side of it, in points."""
const BUS_TEXT_PADDING_POINTS = 2.0f0

"""
Draw the outline from its cached buffer, then the text of every value in view that fits: centred on
the part of the value that is in view, so a value wider than the view still says what it is. A text
too wide is drawn smaller, as far as `min_text_size_points`; one that overruns its crossings even
then is left out, a bare hexagon — and when the values in view are too many for even one character
each at the smallest size, none is measured at all.
"""
function draw_plot_element_culled(element::BusPlotElement, data_to_screen::D, transform::PlotTransform,
    projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    isempty(element.x_starts) && return
    draw_polyline_segments(current_backend(), element.segment_points, element.geometry_key, transform,
        element.color, element.width, BUTT_CAP, projection_matrix; anti_aliasing_width=style.anti_aliasing_width)

    view_left = effective_bounds.x
    view_right = effective_bounds.x + effective_bounds.width
    first_visible = searchsortedfirst(element.x_ends, view_left)
    last_visible = searchsortedlast(element.x_starts, view_right)
    first_visible > last_visible && return

    screen_left, screen_y = data_to_screen(view_left, (element.y_low + element.y_high) / 2.0f0)
    screen_right, _ = data_to_screen(view_right, element.y_low)
    narrowest_text = 0.5f0 * element.min_text_size_points
    (last_visible - first_visible + 1) * narrowest_text > abs(screen_right - screen_left) && return

    font = get_default_font()
    for i in first_visible:last_visible
        text = element.texts[i]
        isempty(text) && continue
        a, b = max(element.x_starts[i], view_left), min(element.x_ends[i], view_right)
        x0, _ = data_to_screen(a, element.y_low)
        x1, _ = data_to_screen(b, element.y_low)
        room = abs(x1 - x0) - 2.0f0 * BUS_TEXT_PADDING_POINTS
        room > narrowest_text || continue
        full_width = measure_word_width_cached(font, text, element.text_size_points)
        size = full_width <= room ? element.text_size_points : element.text_size_points * room / full_width
        size >= element.min_text_size_points || continue
        draw_text_anchored(font, text, (x0 + x1) / 2.0f0, screen_y, size,
            projection_matrix, element.text_color; anchor_x=:center, anchor_y=:middle)
    end
    return
end
