# PlotTextElement: a piece of text placed at a point of the data.
#
# Anchored in *data* space and offset in *screen* space. The anchor follows the data through a pan or
# a zoom, which is what makes it a label of that point rather than a caption laid over the picture;
# the offset stays a fixed number of points, so a label sits beside its marker at every zoom instead
# of drifting onto it as the view closes in.
struct PlotTextElement <: AbstractPlotElement
    x::Float32
    y::Float32
    text::String
    color::Vec4{Float32}
    size_points::Float32
    anchor_x::Symbol             # :left, :center or :right — which side of the text is at the point
    anchor_y::Symbol             # :top, :middle, :bottom or :baseline
    offset::Point2f              # Screen points from the anchor, +x right and +y *up*
    label::String
    muted::Bool
    hovered::Bool
end

"""
    PlotTextElement(x, y, text; color, size_points=12, anchor_x=:center, anchor_y=:middle,
                    offset=Point2f(0, 0), label="", muted=false)

Text drawn at the data point `(x, y)`: a constellation point's symbol, a peak's value, a marker's
name.

`anchor_x`/`anchor_y` say which part of the text sits at the point, and `offset` moves it from there
by a fixed number of screen points — `anchor_x=:left, offset=Point2f(6, 6)` puts the text up and to
the right of a marker, clear of it at any zoom. The offset's y grows *up*, like the data's, so a
positive offset moves text the way the axis reads.

The point counts towards an auto-scaled plot's bounds, so a label is never placed outside the view it
labels. The text's own extent does not — it is measured in points, not in data — so a label at the
edge of the data can overhang the plot area and is clipped there.
"""
function PlotTextElement(x::Real, y::Real, text::AbstractString;
    color::Vec4{Float32}=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 1.0f0),
    size_points::Real=12.0f0,
    anchor_x::Symbol=:center,
    anchor_y::Symbol=:middle,
    offset::Point2f=Point2f(0.0f0, 0.0f0),
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)
    return PlotTextElement(Float32(x), Float32(y), String(text), color, Float32(size_points),
        anchor_x, anchor_y, offset, label, muted, hovered)
end

function PlotTextElement(elem::PlotTextElement;
    x=elem.x,
    y=elem.y,
    text=elem.text,
    color=elem.color,
    size_points=elem.size_points,
    anchor_x=elem.anchor_x,
    anchor_y=elem.anchor_y,
    offset=elem.offset,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)
    return PlotTextElement(x, y, text, color, size_points, anchor_x, anchor_y, offset, label, muted, hovered)
end

toggle_mute(elem::PlotTextElement) = PlotTextElement(elem; muted=(!elem.muted))
toggle_hover(elem::PlotTextElement) = PlotTextElement(elem; hovered=(!elem.hovered))

function get_element_bounds(element::PlotTextElement)::Tuple{Float32,Float32,Float32,Float32}
    (isfinite(element.x) && isfinite(element.y)) || return (NaN32, NaN32, NaN32, NaN32)
    return (element.x, element.x, element.y, element.y)
end

"""
Draw the text at its point. Culled by the anchor alone — a label whose point is out of view labels
nothing on screen — and otherwise clipped by the plot area's scissor like every other element.
"""
function draw_plot_element_culled(element::PlotTextElement, data_to_screen::D, transform::PlotTransform, projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    isempty(element.text) && return
    (element.x >= effective_bounds.x && element.x <= effective_bounds.x + effective_bounds.width &&
     element.y >= effective_bounds.y && element.y <= effective_bounds.y + effective_bounds.height) || return

    screen_x, screen_y = data_to_screen(element.x, element.y)
    # Screen y grows down; the offset is given growing up, like the data.
    draw_text_anchored(get_default_font(), element.text,
        screen_x + element.offset[1], screen_y - element.offset[2],
        element.size_points, projection_matrix, element.color;
        anchor_x=element.anchor_x, anchor_y=element.anchor_y)
    return
end
