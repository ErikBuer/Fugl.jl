"""
How far an axis's *name* sits beyond its tick labels, as a multiple of the label size.
"""
const SURFACE_AXIS_NAME_GAP_FACTOR = 1.6f0

"""
    surface_label_margin(axes_style, style, ticks) -> (horizontal, vertical)

How much room to leave around the box for everything drawn outside it — **sideways**, and
**above and below**, which are not the same number.

Measured rather than a fixed multiple of the label size, because both the tick labels and the axis
names are drawn **centre-anchored** on a point outside the box: half of each one extends further out
than the point it is placed at, and how much further depends on the text. A fixed margin was fine
for "0.5" and clipped "Level [dB]" — which is the shape of bug that only shows up on the one axis
whose name happens to be long.

The two numbers exist because what a label overflows by is its *width* to the side and its
*height* above and below, and the two differ by an order of magnitude: half of
"Doppler ῶ [rad/sample]" is around eight lines' worth of height. Reserving the width on all four
sides — which is what one margin meant — spent most of a card on a band nothing is ever drawn in.

Still one number per axis of the screen, not one per side: which side a given axis's labels land on
is a function of the camera, so a per-side margin would make the box breathe as it turns. Both of
these depend only on the style and the tick values, so the box holds still whatever the camera does.
"""
function surface_label_margin(axes_style::BoxAxesStyle, style::Plot3Style,
    ticks::NTuple{3,Vector{Float32}})::NamedTuple{(:horizontal, :vertical),Tuple{Float32,Float32}}
    axes_style.show_tick_labels || return (horizontal=0.0f0, vertical=0.0f0)

    font = get_default_font()
    half_width(text) = measure_word_width_cached(font, text, style.label_size_points) / 2.0f0

    # The two offsets labels are pushed out by, which are the ones `draw_surface_tick_labels` uses —
    # the two must agree, or a name is placed outside the space set aside for it.
    tick_offset = SURFACE_TICK_LENGTH + SURFACE_TICK_LABEL_GAP + style.label_size_points / 2.0f0
    name_offset = SURFACE_TICK_LENGTH + SURFACE_TICK_LABEL_GAP + style.label_size_points +
                  SURFACE_AXIS_NAME_GAP_FACTOR * style.label_size_points

    widest_tick = 0.0f0
    for axis in 1:3
        step = length(ticks[axis]) >= 2 ? ticks[axis][2] - ticks[axis][1] : nothing
        format = surface_tick_formats(axes_style)[axis]
        for tick in ticks[axis]
            widest_tick = max(widest_tick,
                half_width(tick_label(format, Float64(tick), style.tick_significant_digits; step=step)))
        end
    end

    widest_name = 0.0f0
    has_name = false
    for name in (axes_style.x_label, axes_style.y_label, axes_style.z_label)
        isempty(name) && continue
        has_name = true
        widest_name = max(widest_name, half_width(name))
    end

    horizontal = max(tick_offset + widest_tick,
        has_name ? name_offset + widest_name : 0.0f0)
    # Vertically a label is one line tall however wide it is, so all that is reserved is the offset
    # it is pushed out by plus half that line.
    vertical = max(tick_offset, has_name ? name_offset : 0.0f0) + style.label_size_points / 2.0f0

    return (horizontal=horizontal, vertical=vertical)
end

"""
The three axes' tick formats in axis order, so the label writers can index them the way they index
the ticks themselves.
"""
surface_tick_formats(axes_style::BoxAxesStyle)::NTuple{3,AbstractTickFormat} =
    (axes_style.x_tick_format, axes_style.y_tick_format, axes_style.z_tick_format)

"""
Length of a tick mark, and the gap between it and its label, both in points.
"""
const SURFACE_TICK_LENGTH = 5.0f0
const SURFACE_TICK_LABEL_GAP = 4.0f0

"""
Roughly how many ticks each axis gets. Three axes share one picture here, so each carries fewer
than a cartesian plot's would.
"""
const SURFACE_TICK_COUNT = 5

"""
How much room an axis that spans nothing is given, as a fraction of the largest axis that does.

A tenth: enough that a flat layout sits in a box rather than on a plane, little enough that the
flatness is obvious. The number matters less than the fact that it is *relative* — an absolute
padding is wrong at every scale but one.
"""
const SURFACE_DEGENERATE_AXIS_FRACTION = 0.1f0

"""
    surface_axis_ranges(elements) -> (x_range, y_range, z_range)

The three data ranges the box spans, with any axis that spans nothing given room proportionate to
the ones that do.

This is the only place a degenerate axis is widened, and it has to be a single place that sees all
three. Flat data is ordinary here — a planar array is flat in z, a linear one in y as well, a
constant surface in its value — and the box still needs three dimensions to be drawn in. Widening
such an axis by a fixed amount gives a picture whose proportions depend on what units the data
happens to be in: half a millimetre of invented z against a metre of x is a box with the data
pressed into a scratch along its floor.

All three degenerate — a single point — gets a unit box, because there is nothing to be
proportionate to.
"""
function surface_axis_ranges(elements::Vector{<:AbstractPlotElement})
    x_range, y_range = surface_footprint(elements)
    z_range = something(surface_value_range(elements), (0.0f0, 1.0f0))

    spans = (x_range[2] - x_range[1], y_range[2] - y_range[1], z_range[2] - z_range[1])
    largest = maximum(span -> isfinite(span) ? abs(span) : 0.0f0, spans)
    padding = largest > 0.0f0 ? SURFACE_DEGENERATE_AXIS_FRACTION * largest : 1.0f0

    widen(range) = range[2] > range[1] ? range :
                   (range[1] - padding / 2.0f0, range[1] + padding / 2.0f0)

    return (widen(x_range), widen(y_range), widen(z_range))
end

"""
    surface_equal_axis_ranges(x_range, y_range, z_range) -> (x_range, y_range, z_range)

The three ranges grown about their own middles to the longest one's span, so that drawn in a cube
one unit is the same length along every axis.

What arrows need: a box that stretches each axis to fill it turns a vector's direction along with
its length, and a beam pointing at 45° would be drawn at whatever angle the data's extents made it.
Growing the short axes, rather than shrinking the long one, keeps every point in the box.
"""
function surface_equal_axis_ranges(x_range::Tuple{Float32,Float32}, y_range::Tuple{Float32,Float32},
    z_range::Tuple{Float32,Float32})
    span = max(surface_span(x_range), surface_span(y_range), surface_span(z_range))
    grow(range) = (middle = (range[1] + range[2]) / 2.0f0; (middle - span / 2.0f0, middle + span / 2.0f0))
    return (grow(x_range), grow(y_range), grow(z_range))
end

"""
The x and y extents the plot's 3D elements cover between them, or the unit square when there is
nothing to ask — an empty plot draws its frame rather than nothing, exactly as the cartesian one
does.

Asked of every `AbstractPlot3Element` through `get_element_bounds`, the same question every 2D plot
element already answers, so a scatter and a surface in one box share one footprint and one set of
axes. Anything in the list that is not a 3D element contributes nothing (see `plot3_element.jl`).
"""
function surface_footprint(elements::Vector{<:AbstractPlotElement})
    x_low = Inf32
    x_high = -Inf32
    y_low = Inf32
    y_high = -Inf32
    for element in elements
        element isa AbstractPlot3Element || continue
        element.muted && continue
        bounds = get_element_bounds(element)
        x_low = min(x_low, bounds[1], bounds[2])
        x_high = max(x_high, bounds[1], bounds[2])
        y_low = min(y_low, bounds[3], bounds[4])
        y_high = max(y_high, bounds[3], bounds[4])
    end
    x_low <= x_high || return ((0.0f0, 1.0f0), (0.0f0, 1.0f0))
    # Degenerate extents are passed through as they are; `surface_axis_ranges` gives them room,
    # where the other axes are in view to be proportionate to.
    return ((x_low, x_high), (y_low, y_high))
end

"""
Half the box's extent along one axis, in box coordinates.
"""
surface_half_extent(projection::SurfaceProjection, axis::Int)::Float32 =
    axis == 3 ? projection.z_aspect / 2.0f0 : SURFACE_BOX_SPAN / 2.0f0

"""
Where a data value on one axis sits in box coordinates.
"""
function surface_axis_coordinate(projection::SurfaceProjection, axis::Int, value::Real)::Float32
    range = axis == 1 ? projection.x_range : axis == 2 ? projection.y_range : projection.z_range
    extent = axis == 3 ? projection.z_aspect : SURFACE_BOX_SPAN
    middle = (range[1] + range[2]) / 2.0f0
    return extent * (Float32(value) - middle) / surface_span(range)
end

"""
A box-space point given one coordinate per axis, addressed by axis index — what the pane, edge and
label code builds its geometry with, so a face on x and a face on y are the same three lines.
"""
function surface_face_point(fixed_axis::Int, fixed_value::Float32,
    axis_a::Int, value_a::Float32, axis_b::Int, value_b::Float32)::NTuple{3,Float32}
    return ntuple(index -> index == fixed_axis ? fixed_value :
                           index == axis_a ? value_a : value_b, 3)
end

"""
The two axes a face is spread over, given the axis its normal points along.
"""
surface_face_axes(fixed_axis::Int)::Tuple{Int,Int} =
    fixed_axis == 1 ? (2, 3) : fixed_axis == 2 ? (1, 3) : (1, 2)

"""
Fill the three back walls of the box and rule them with the tick grid.

Only the back walls: the near ones are between the viewer and the data, and a box drawn closed is a
box with its contents inside it. Which three are at the back follows from the camera — a wall faces
away when its outward normal points away — so the picture stays a box from every angle without
anything being said about angles.
"""
function draw_surface_panes(projection::SurfaceProjection, axes_style::BoxAxesStyle, style::Plot3Style,
    ticks::NTuple{3,Vector{Float32}}, projection_matrix::Mat4{Float32})

    (axes_style.show_panes || axes_style.show_grid || axes_style.show_box) || return

    grid_batch = LineBatch()

    for fixed_axis in 1:3, side in (-1.0f0, 1.0f0)
        # Outward normal of this wall, in box coordinates, dotted with the direction to the camera.
        # Positive means the wall faces the viewer, and a wall facing the viewer is in front of the
        # data.
        projection.view[fixed_axis] * side < 0.0f0 || continue

        fixed_value = side * surface_half_extent(projection, fixed_axis)
        axis_a, axis_b = surface_face_axes(fixed_axis)
        extent_a = surface_half_extent(projection, axis_a)
        extent_b = surface_half_extent(projection, axis_b)

        corners = Point2f[
            surface_project_cube(projection, surface_face_point(fixed_axis, fixed_value, axis_a, -extent_a, axis_b, -extent_b)),
            surface_project_cube(projection, surface_face_point(fixed_axis, fixed_value, axis_a, extent_a, axis_b, -extent_b)),
            surface_project_cube(projection, surface_face_point(fixed_axis, fixed_value, axis_a, extent_a, axis_b, extent_b)),
            surface_project_cube(projection, surface_face_point(fixed_axis, fixed_value, axis_a, -extent_a, axis_b, extent_b)),
        ]

        axes_style.show_panes && draw_rectangle(current_backend(), corners, axes_style.pane_color, projection_matrix)

        if axes_style.show_grid
            for (tick_axis, other_axis, other_extent) in ((axis_a, axis_b, extent_b), (axis_b, axis_a, extent_a))
                for tick in ticks[tick_axis]
                    coordinate = surface_axis_coordinate(projection, tick_axis, tick)
                    abs(coordinate) <= surface_half_extent(projection, tick_axis) + 1.0f-4 || continue
                    add_line!(grid_batch, Point2f[
                            surface_project_cube(projection, surface_face_point(fixed_axis, fixed_value, tick_axis, coordinate, other_axis, -other_extent)),
                            surface_project_cube(projection, surface_face_point(fixed_axis, fixed_value, tick_axis, coordinate, other_axis, other_extent))
                        ], axes_style.grid_color, axes_style.grid_width, SOLID)
                end
            end
        end

        if axes_style.show_box
            for index in 1:4
                add_line!(grid_batch, Point2f[corners[index], corners[mod1(index + 1, 4)]],
                    axes_style.axis_color, axes_style.axis_width, SOLID)
            end
        end
    end

    draw_lines(current_backend(), grid_batch, projection_matrix; anti_aliasing_width=style.anti_aliasing_width)
    return
end

"""
The edge of the box an axis is labelled along, as its two endpoints in box coordinates.

The candidates are the four edges parallel to that axis; the one chosen is whose midpoint projects
*furthest from the centre of the picture*, which is the silhouette — so the labels sit outside the
box at every angle instead of being written across it.

Only the lower two of the four horizontal candidates are considered while the camera is above the
plane (and the upper two below it): a labelled top edge reads as a ceiling.

The vertical axis is labelled on the *leftmost* edge instead. The projection is parallel, so
opposite vertical edges always project the same distance from the centre: "furthest" is a tie at
every angle, settled by rounding, and the labels flickered from one side of the box to the other as
it turned. Leftmost still changes corners as the surface turns, but once, where two corners pass.
"""
function surface_label_edge(projection::SurfaceProjection, axis::Int)
    extent = surface_half_extent(projection, axis)
    axis_a, axis_b = surface_face_axes(axis)
    extent_a = surface_half_extent(projection, axis_a)
    extent_b = surface_half_extent(projection, axis_b)

    center = surface_project_cube(projection, (0.0f0, 0.0f0, 0.0f0))
    best_distance = -Inf32
    best = ((0.0f0, 0.0f0, 0.0f0), (0.0f0, 0.0f0, 0.0f0))

    for side_a in (-1.0f0, 1.0f0), side_b in (-1.0f0, 1.0f0)
        if axis != 3
            # `axis_b` is the vertical one for a horizontal axis (see `surface_face_axes`).
            wanted = projection.view[3] >= 0.0f0 ? -1.0f0 : 1.0f0
            side_b == wanted || continue
        end

        low = surface_face_point(axis, -extent, axis_a, side_a * extent_a, axis_b, side_b * extent_b)
        high = surface_face_point(axis, extent, axis_a, side_a * extent_a, axis_b, side_b * extent_b)
        middle = ntuple(index -> (low[index] + high[index]) / 2.0f0, 3)

        projected = surface_project_cube(projection, middle)
        distance = axis == 3 ? center[1] - projected[1] :
                   (projected[1] - center[1])^2 + (projected[2] - center[2])^2
        if distance > best_distance
            best_distance = distance
            best = (low, high)
        end
    end
    return best
end

"""
Tick marks, tick labels and the axis name for all three axes.

Drawn after the surface, and outside the box, so nothing has to be said about whether the surface
covers them. Each axis's labels are pushed away from the centre of the picture along the direction
its edge sits in, which is what keeps them off the box at every angle.
"""
function draw_surface_tick_labels(projection::SurfaceProjection, axes_style::BoxAxesStyle, style::Plot3Style,
    ticks::NTuple{3,Vector{Float32}}, projection_matrix::Mat4{Float32})

    axes_style.show_tick_labels || return

    font = get_default_font()
    center = surface_project_cube(projection, (0.0f0, 0.0f0, 0.0f0))
    tick_batch = LineBatch()
    axis_names = (axes_style.x_label, axes_style.y_label, axes_style.z_label)

    for axis in 1:3
        low, high = surface_label_edge(projection, axis)
        axis_a, axis_b = surface_face_axes(axis)

        middle = ntuple(index -> (low[index] + high[index]) / 2.0f0, 3)
        projected_middle = surface_project_cube(projection, middle)
        away_x = projected_middle[1] - center[1]
        away_y = projected_middle[2] - center[2]
        norm = sqrt(away_x^2 + away_y^2)
        if norm <= 0.0f0
            away_x, away_y, norm = 0.0f0, 1.0f0, 1.0f0
        end
        away_x /= norm
        away_y /= norm

        step = length(ticks[axis]) >= 2 ? ticks[axis][2] - ticks[axis][1] : nothing
        format = surface_tick_formats(axes_style)[axis]
        for tick in ticks[axis]
            coordinate = surface_axis_coordinate(projection, axis, tick)
            abs(coordinate) <= surface_half_extent(projection, axis) + 1.0f-4 || continue

            point = surface_face_point(axis, coordinate, axis_a, low[axis_a], axis_b, low[axis_b])
            anchor = surface_project_cube(projection, point)

            add_line!(tick_batch, Point2f[anchor,
                    Point2f(anchor[1] + away_x * SURFACE_TICK_LENGTH, anchor[2] + away_y * SURFACE_TICK_LENGTH)],
                axes_style.axis_color, axes_style.axis_width, SOLID)

            offset = SURFACE_TICK_LENGTH + SURFACE_TICK_LABEL_GAP + style.label_size_points / 2.0f0

            draw_text_anchored(font, tick_label(format, Float64(tick), style.tick_significant_digits; step=step),
                anchor[1] + away_x * offset, anchor[2] + away_y * offset,
                style.label_size_points, projection_matrix, style.label_color;
                anchor_x=:center, anchor_y=:middle)
        end

        name = axis_names[axis]
        isempty(name) && continue
        # The same numbers `surface_label_margin` reserved room for — the two must agree, or a name
        # is placed outside the space set aside for it.
        offset = SURFACE_TICK_LENGTH + SURFACE_TICK_LABEL_GAP + style.label_size_points +
                 SURFACE_AXIS_NAME_GAP_FACTOR * style.label_size_points
        draw_text_anchored(font, name,
            projected_middle[1] + away_x * offset, projected_middle[2] + away_y * offset,
            style.label_size_points, projection_matrix, style.label_color;
            anchor_x=:center, anchor_y=:middle)
    end

    draw_lines(current_backend(), tick_batch, projection_matrix; anti_aliasing_width=style.anti_aliasing_width)
    return
end

# ── BoxAxes through the axes interface ────────────────────────────────────────

"""What a `BoxAxes` decides before drawing: the area, the three ranges, the box's height, the ticks."""
struct BoxAxesLayout
    area::Rectangle
    x_range::Tuple{Float32,Float32}
    y_range::Tuple{Float32,Float32}
    z_range::Tuple{Float32,Float32}
    z_aspect::Float32
    ticks::NTuple{3,Vector{Float32}}
end

"""
The three ranges the box spans: the axes' own limits where they give them, the data's otherwise
(`surface_axis_ranges`), grown to a cube with `equal_axes`.
"""
function box_axes_ranges(axes::BoxAxes, elements::Vector{<:AbstractPlotElement})
    x_range, y_range, z_range = surface_axis_ranges(elements)
    x_range = something(axes.x_limits, x_range)
    y_range = something(axes.y_limits, y_range)
    z_range = something(axes.z_limits, z_range)
    axes.equal_axes && return (surface_equal_axis_ranges(x_range, y_range, z_range)..., SURFACE_BOX_SPAN)
    return (x_range, y_range, z_range, axes.z_aspect)
end

function plot3_axes_layout(axes::BoxAxes, axes_style::BoxAxesStyle, style::Plot3Style,
    elements::Vector{<:AbstractPlotElement}, x::Float32, y::Float32, width::Float32, height::Float32)

    x_range, y_range, z_range, z_aspect = box_axes_ranges(axes, elements)

    # The ticks first: what is written outside the box is what decides how much room the box has
    # (`surface_label_margin`), and they follow from the data ranges alone rather than from the
    # projection, so there is no circularity to break.
    ticks = (
        generate_tick_positions(x_range[1], x_range[2], SURFACE_TICK_COUNT; format=axes_style.x_tick_format),
        generate_tick_positions(y_range[1], y_range[2], SURFACE_TICK_COUNT; format=axes_style.y_tick_format),
        generate_tick_positions(z_range[1], z_range[2], SURFACE_TICK_COUNT; format=axes_style.z_tick_format)
    )

    margin = surface_label_margin(axes_style, style, ticks)
    area = Rectangle(x + margin.horizontal, y + margin.vertical,
        width - 2.0f0 * margin.horizontal, height - 2.0f0 * margin.vertical)
    (area.width > 0.0f0 && area.height > 0.0f0) || return nothing
    return BoxAxesLayout(area, x_range, y_range, z_range, z_aspect, ticks)
end

plot3_axes_fit(layout::BoxAxesLayout, azimuth::Float32, elevation::Float32, zoom::Float32)::SurfaceProjection =
    fit_surface_projection(layout.area; azimuth=azimuth, elevation=elevation, zoom=zoom,
        z_aspect=layout.z_aspect, x_range=layout.x_range, y_range=layout.y_range, z_range=layout.z_range)

# Back walls first: they are the thing the data is seen against, and the only faces of the box a
# viewer outside it can see the inside of.
draw_plot3_axes_backdrop(layout::BoxAxesLayout, axes_style::BoxAxesStyle, style::Plot3Style,
    projection::SurfaceProjection, projection_matrix::Mat4{Float32}) =
    draw_surface_panes(projection, axes_style, style, layout.ticks, projection_matrix)

draw_plot3_axes_labels(layout::BoxAxesLayout, axes_style::BoxAxesStyle, style::Plot3Style,
    ::Vector{<:AbstractPlotElement}, projection::SurfaceProjection, projection_matrix::Mat4{Float32}) =
    draw_surface_tick_labels(projection, axes_style, style, layout.ticks, projection_matrix)
