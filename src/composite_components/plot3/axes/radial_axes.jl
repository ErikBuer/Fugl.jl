# ── What spherical and cylindrical axes share: a radius that is a scale ───────

"""The coordinate system whose radius the axes' scale reads: `:spherical` or `:cylindrical`."""
plot3_radial_coordinates(::SphericalAxes)::Symbol = :spherical
plot3_radial_coordinates(::CylindricalAxes)::Symbol = :cylindrical

"""Radial axes with their limits replaced — the one copy the shared code needs."""
plot3_with_radial_limits(axes::SphericalAxes, r_min::Float32, r_max::Float32, auto_scale::Bool) =
    SphericalAxes(axes; r_min=r_min, r_max=r_max, auto_scale=auto_scale)
plot3_with_radial_limits(axes::CylindricalAxes, r_min::Float32, r_max::Float32, auto_scale::Bool) =
    CylindricalAxes(axes; r_min=r_min, r_max=r_max, auto_scale=auto_scale)

"""
    plot3_radial_range(element, coords) -> Union{Nothing,Tuple{Float32,Float32}}

The radial values an element holds on axes whose own system is `coords` — what an auto-scaled
radial axis follows — or `nothing` from an element that has none there.
"""
plot3_radial_range(::AbstractPlotElement, ::Symbol)::Union{Nothing,Tuple{Float32,Float32}} = nothing

"""
    plot3_radial_data_range(elements, coords) -> Union{Nothing,Tuple{Float32,Float32}}

The radial values the elements hold between them on axes whose own system is `coords`, or
`nothing` when none holds anything finite there.
"""
function plot3_radial_data_range(elements::Vector{<:AbstractPlotElement},
    coords::Symbol)::Union{Nothing,Tuple{Float32,Float32}}
    low, high = Inf32, -Inf32
    for element in elements
        element isa AbstractPlot3Element || continue
        plot_element_muted(element) && continue
        range = as_plot3_element(element -> plot3_radial_range(element, coords), element)
        range === nothing && continue
        low = min(low, range[1])
        high = max(high, range[2])
    end
    low <= high || return nothing
    return (low, high)
end

"""
    plot3_radial_limits(axes, elements) -> (r_min, r_max)

What the radius spans: the axes' own limits, or — while `auto_scale` is set — the extent of the
data. A range that has collapsed to nothing is widened to something drawable, so a constant
pattern (or one sample) draws a shell rather than dividing every facet by zero.
"""
function plot3_radial_limits(axes::AbstractRadialAxes3,
    elements::Vector{<:AbstractPlotElement})::Tuple{Float32,Float32}
    r_min, r_max = axes.r_min, axes.r_max
    if axes.auto_scale
        data = plot3_radial_data_range(elements, plot3_radial_coordinates(axes))
        data === nothing || ((r_min, r_max) = data)
    end
    r_max > r_min && return (r_min, r_max)
    return (r_min, r_min + 1.0f0)
end

function resolve_plot3_axes(axes::AbstractRadialAxes3, elements::Vector{<:AbstractPlotElement})::AbstractAxes3
    r_min, r_max = plot3_radial_limits(axes, elements)
    return plot3_with_radial_limits(axes, r_min, r_max, axes.auto_scale)
end

"""
Ctrl/Cmd + scroll moves the outer limit, Ctrl/Cmd + Shift + scroll the inner one
(`radial_scale_gesture`), from the limits on screen — an auto-scaled plot's first zoom starts from
what is drawn, not from what the state was made with — and auto-scaling stops: a user who has said
what they want to see is not overruled by the next frame of data.
"""
function plot3_axes_gesture(axes::AbstractRadialAxes3, elements::Vector{<:AbstractPlotElement},
    input::InputState)
    gesture = radial_scale_gesture(input)
    gesture === nothing && return nothing
    r_min, r_max = radial_scale_zoom(plot3_radial_limits(axes, elements)..., gesture)
    return plot3_with_radial_limits(axes, r_min, r_max, false)
end

reset_plot3_axes(axes::AbstractRadialAxes3)::AbstractAxes3 =
    plot3_with_radial_limits(axes, axes.r_min, axes.r_max, true)

plot3_radial_map(axes::AbstractRadialAxes3, coords::Symbol)::Plot3RadialMap =
    coords === plot3_radial_coordinates(axes) ? Plot3RadialMap(true, axes.r_min, axes.r_max) : PLOT3_LENGTH_RADIUS

# ── Rings, spokes and their labels ────────────────────────────────────────────

"""
    plot3_ring_levels(ring_step, (r_min, r_max)) -> Vector{Tuple{Float32,Float32}}

The rings to draw, as (value, radius as a fraction of the rim).

On **round multiples of `ring_step`**, the way an axis is ticked — not stepped down from the outer
limit. That is what makes the plot readable in absolute units: an antenna peaking at 14.3 dBi gets
rings at 10, 0 and -10 dBi, numbers a reader can do arithmetic with, rather than at 14.3, 4.3 and
-5.7, which are not. A quantity normalized to a round peak is unchanged by this, since 0 is a
multiple of everything.

`r_min` itself gets no ring: a circle of radius zero is a dot. `r_max` gets one only if it happens
to land on a multiple, in which case it coincides with the rim.
"""
function plot3_ring_levels(ring_step::Float32,
    scale::Tuple{Float32,Float32})::Vector{Tuple{Float32,Float32}}

    r_min, r_max = scale
    span = r_max - r_min
    span > 0.0f0 || return Tuple{Float32,Float32}[]

    rings = Tuple{Float32,Float32}[]
    # From the highest multiple of the step at or below the outer limit, inward.
    level = floor(r_max / ring_step) * ring_step
    # A step far finer than the span would ask for thousands of rings; the guard is on the count
    # rather than on the step, because what is too fine depends on the span and not on the unit.
    while level > r_min + span * 1.0f-4 && length(rings) < PLOT3_MAX_RINGS
        push!(rings, (Float32(level), Float32((level - r_min) / span)))
        level -= ring_step
    end
    return rings
end

"""
Most rings a plot will draw, whatever step it is asked for. A guard against a step so fine that the
rings become a filled disc and the frame takes a second to build.
"""
const PLOT3_MAX_RINGS = 32

"""
What a ring is called: its own value, and the unit `label` names. Through the shared tick formatter
rather than rounded to an integer here — the unit is the caller's, and a scale in volts per metre
has rings at 0.25 and 0.5 as readily as one in decibels has them at -10 and -20.
"""
function plot3_ring_label(level::Float32, ring_step::Float32, label::String, digits::Int)::String
    text = tick_label(NUMERIC_TICKS, Float64(level), digits; step=Float64(ring_step))
    return isempty(label) ? text : string(text, " ", label)
end

"""
What a spoke is called: its azimuth, in degrees or in multiples of π, spelled as `PolarPlot` spells
its angular labels so the plots do not disagree about what an angle looks like.
"""
function plot3_angle_label(angle::Float32, format::Symbol)::String
    wrapped = mod(angle, 2.0f0 * Float32(π))
    format === :degrees && return string(round(Int, rad2deg(wrapped)), "°")
    multiple = wrapped / Float32(π)
    abs(multiple) < 0.01f0 && return "0"
    return string(round(multiple, digits=2), "π")
end

"""
Whether an angle is one of the directions being shown, allowing for a full turn's worth of
wrapping — a spoke at 0 belongs to a view running from 0 to 2π and equally to one running from
-π to π.
"""
function plot3_angle_within(angle::Float32, limits::Tuple{Float32,Float32})::Bool
    low, high = limits
    high > low || return false
    wrapped = low + mod(angle - low, 2.0f0 * Float32(π))
    return wrapped <= high + 1.0f-4
end

"""
Write each ring's value just outside it, at its rightmost point on screen — the silhouette from
wherever the camera is — so the numbers stay clear of the data. `ring_point(radius, phi)` is a
point of the ring in box coordinates.

**A label that would not fit is dropped**, outermost first kept. Concentric rings crowd together as
the plot gets smaller, and four labels printed over each other say less than one: what survives is
the outer rings, which are the ones a reader is working from. The rings themselves are all drawn.
"""
function draw_plot3_ring_labels(rings::Vector{Tuple{Float32,Float32}}, ring_point::Function,
    ring_step::Float32, label::String, style::Plot3Style, projection::SurfaceProjection,
    projection_matrix::Mat4{Float32})

    font = get_default_font()
    gap = style.label_size_points / 2.0f0
    previous_left = Inf32

    for (level, radius) in rings
        radius > 0.0f0 || continue
        anchor = Point2f(-Inf32, 0.0f0)
        for step in 0:(PLOT3_CURVE_SEGMENTS-1)
            phi = 2.0f0 * Float32(π) * Float32(step) / Float32(PLOT3_CURVE_SEGMENTS)
            projected = surface_project_cube(projection, ring_point(radius, phi))
            projected[1] > anchor[1] && (anchor = projected)
        end

        text = plot3_ring_label(level, ring_step, label, style.tick_significant_digits)
        left = anchor[1] + gap
        left + measure_word_width_cached(font, text, style.label_size_points) + gap <= previous_left || continue

        draw_text_anchored(font, text, left, anchor[2],
            style.label_size_points, projection_matrix, style.label_color;
            anchor_x=:left, anchor_y=:middle)
        previous_left = left
    end
    return
end

"""
Write `text` a label's height beyond `tip` (box coordinates), along the direction from `centre` to
it on screen — where a spoke or an arrow points. Nothing when that direction is nothing: pointing
straight at the viewer, a label on the tip would sit on what it names.
"""
function draw_plot3_label_beyond(text::String, tip::NTuple{3,Float32}, centre::Point2f,
    color::Vec4{Float32}, style::Plot3Style, projection::SurfaceProjection, projection_matrix::Mat4{Float32})
    projected = surface_project_cube(projection, tip)
    away_x = projected[1] - centre[1]
    away_y = projected[2] - centre[2]
    norm = sqrt(away_x^2 + away_y^2)
    norm > 1.0f-3 || return
    offset = style.label_size_points
    draw_text_anchored(get_default_font(), text,
        projected[1] + offset * away_x / norm, projected[2] + offset * away_y / norm,
        style.label_size_points, projection_matrix, color; anchor_x=:center, anchor_y=:middle)
    return
end

"""
Each arrow's `label`, written just past its tip. A plot with a radial scale has no legend, so an
arrow's name is said where the arrow is.
"""
function draw_plot3_arrow_labels(elements::Vector{<:AbstractPlotElement}, axes::AbstractAxes3,
    style::Plot3Style, projection::SurfaceProjection, projection_matrix::Mat4{Float32})
    centre = surface_project_cube(projection, (0.0f0, 0.0f0, 0.0f0))
    for element in elements
        element isa Vector3Element || continue
        isempty(element.label) && continue
        color = element.muted ? Vec4{Float32}(element.color[1], element.color[2], element.color[3],
            0.4f0 * element.color[4]) : element.color
        map = plot3_radial_map(axes, element.coords)
        for index in eachindex(element.origins)
            tip = vector3_tip(element, index, map)
            all(isfinite, tip) || continue
            draw_plot3_label_beyond(element.label, surface_cube_point(projection, tip[1], tip[2], tip[3]),
                centre, color, style, projection, projection_matrix)
        end
    end
    return
end
