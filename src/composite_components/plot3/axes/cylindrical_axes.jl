# ── CylindricalAxes: a polar plot extruded along z ────────────────────────────

"""
What a `CylindricalAxes` decides before drawing: the area, the radial scale on screen, the azimuths
shown, the z range and the ticks on it, and the cylinder's height in box space.
"""
struct CylindricalAxesLayout
    area::Rectangle
    scale::Tuple{Float32,Float32}
    phi_limits::Tuple{Float32,Float32}
    z_range::Tuple{Float32,Float32}
    height::Float32                  # Box-space height; the diameter is `SURFACE_BOX_SPAN`
    ticks::Vector{Float32}
    axes::CylindricalAxes
end

"""
A point of the cylinder in box coordinates: `radius` a fraction of the wall's, `phi` from +x, `z` in
box space (from `-height/2` at the floor to `height/2` at the top).
"""
function cylinder_cube_point(radius::Float32, phi::Float32, z::Float32)::NTuple{3,Float32}
    sin_phi, cos_phi = sincos(phi)
    return (PATTERN_RADIUS * radius * cos_phi, PATTERN_RADIUS * radius * sin_phi, z)
end

"""
The z range the cylinder spans: the axes' own limits, or the extent of the data's z, with a range
that spans nothing given a unit's room about its value.
"""
function cylindrical_z_range(axes::CylindricalAxes, elements::Vector{<:AbstractPlotElement})::Tuple{Float32,Float32}
    axes.z_limits === nothing || return axes.z_limits
    z_range = something(surface_value_range(elements), (0.0f0, 1.0f0))
    z_range[2] > z_range[1] && return z_range
    return (z_range[1] - 0.5f0, z_range[1] + 0.5f0)
end

"""Where a z value sits in box coordinates, between `-height/2` and `height/2`."""
cylindrical_box_z(layout::CylindricalAxesLayout, z::Real)::Float32 =
    layout.height * (Float32(z) - (layout.z_range[1] + layout.z_range[2]) / 2.0f0) / surface_span(layout.z_range)

function plot3_axes_layout(axes::CylindricalAxes, axes_style::CylindricalAxesStyle, style::Plot3Style,
    elements::Vector{<:AbstractPlotElement}, x::Float32, y::Float32, width::Float32, height::Float32)

    z_range = cylindrical_z_range(axes, elements)
    ticks = generate_tick_positions(z_range[1], z_range[2], SURFACE_TICK_COUNT; format=axes_style.z_tick_format)

    font = get_default_font()
    label_size = style.label_size_points
    spoke_room = axes_style.show_spokes && axes_style.show_spoke_labels ? 1.5f0 * label_size : 0.0f0
    ring_room = axes_style.show_rings && axes_style.show_ring_labels ? spherical_ring_label_margin(style) : 0.0f0
    tick_room = 0.0f0
    if axes_style.show_tick_labels
        step = length(ticks) >= 2 ? ticks[2] - ticks[1] : nothing
        for tick in ticks
            text = tick_label(axes_style.z_tick_format, Float64(tick), style.tick_significant_digits; step=step)
            tick_room = max(tick_room, measure_word_width_cached(font, text, label_size))
        end
        tick_room += SURFACE_TICK_LENGTH + SURFACE_TICK_LABEL_GAP
    end
    name_room = axes_style.show_tick_labels && !isempty(axes_style.z_label) ? 2.0f0 * label_size : 0.0f0

    inset_x = max(spoke_room, ring_room, tick_room)
    inset_y = max(spoke_room, name_room, label_size / 2.0f0)
    area = Rectangle(x + inset_x, y + inset_y, width - 2.0f0 * inset_x, height - 2.0f0 * inset_y)
    (area.width > 0.0f0 && area.height > 0.0f0) || return nothing

    phi_limits = axes.phi_limits[2] > axes.phi_limits[1] ? axes.phi_limits : PLOT3_FULL_PHI
    return CylindricalAxesLayout(area, (axes.r_min, axes.r_max), phi_limits, z_range,
        axes.z_aspect * SURFACE_BOX_SPAN, ticks, axes)
end

"""
The cylinder fitted into the area: the shown part of its wall at the floor and the top, and its
axis, measured from this angle (`fit_plot3_points`). Data space is the unit disc across and the
data's z up, so a Cartesian (1, 0, z) is on the wall.
"""
function plot3_axes_fit(layout::CylindricalAxesLayout, azimuth::Float32, elevation::Float32,
    zoom::Float32)::SurfaceProjection
    half = layout.height / 2.0f0
    points = NTuple{3,Float32}[(0.0f0, 0.0f0, -half), (0.0f0, 0.0f0, half)]
    low, high = layout.phi_limits
    for step in 0:PLOT3_FIT_SAMPLES, z in (-half, half)
        phi = low + (high - low) * Float32(step) / Float32(PLOT3_FIT_SAMPLES)
        push!(points, cylinder_cube_point(1.0f0, phi, z))
    end
    unit = (-1.0f0, 1.0f0)
    return fit_plot3_points(layout.area, azimuth, elevation, zoom, points, unit, unit,
        layout.z_range, layout.height)
end

"""
The wall — its rim at the floor and the top, and lines up it at the spokes and at the edges of a
partial turn — the z axis up the middle (`r_min`), and on the floor the rings of constant value and
the spokes. All of it depth-sorted with the data, so what is plotted hides what is behind it.
"""
function collect_plot3_axes_primitives!(primitives::Vector{Plot3Primitive}, layout::CylindricalAxesLayout,
    axes_style::CylindricalAxesStyle, ::Plot3Style, projection::SurfaceProjection)

    half = layout.height / 2.0f0
    low, high = layout.phi_limits
    span = high - low
    full_turn = span >= 2.0f0 * Float32(π) - 1.0f-4

    if axes_style.show_shell
        for z in (-half, half)
            push_plot3_curve!(primitives, projection, axes_style.shell_color, axes_style.shell_width,
                step -> cylinder_cube_point(1.0f0, low + span * step, z))
        end
        uprights = Float32[phi for phi in axes_style.spoke_angles if plot3_angle_within(phi, layout.phi_limits)]
        full_turn || append!(uprights, (low, high))
        for phi in uprights
            push_plot3_curve!(primitives, projection, axes_style.shell_color, axes_style.shell_width,
                step -> cylinder_cube_point(1.0f0, phi, -half + layout.height * step); segments=8)
        end
        push_plot3_curve!(primitives, projection, axes_style.spoke_color, axes_style.spoke_width,
            step -> (0.0f0, 0.0f0, -half + layout.height * step); segments=8)
    end

    if axes_style.show_rings
        for (_, radius) in plot3_ring_levels(axes_style.ring_step, layout.scale)
            radius > 0.0f0 || continue
            push_plot3_curve!(primitives, projection, axes_style.ring_color, axes_style.ring_width,
                step -> cylinder_cube_point(radius, low + span * step, -half))
        end
    end

    if axes_style.show_spokes
        for phi in axes_style.spoke_angles
            plot3_angle_within(phi, layout.phi_limits) || continue
            push_plot3_curve!(primitives, projection, axes_style.spoke_color, axes_style.spoke_width,
                step -> cylinder_cube_point(step, phi, -half); segments=8)
        end
    end
    return primitives
end

"""
The ring values and the spokes' azimuths on the floor, the arrows' names, and the z axis's ticks up
the wall's leftmost line on screen — the silhouette, so the numbers are written beside the cylinder
rather than across it.
"""
function draw_plot3_axes_labels(layout::CylindricalAxesLayout, axes_style::CylindricalAxesStyle,
    style::Plot3Style, elements::Vector{<:AbstractPlotElement}, projection::SurfaceProjection,
    projection_matrix::Mat4{Float32})

    half = layout.height / 2.0f0
    if axes_style.show_rings && axes_style.show_ring_labels
        draw_plot3_ring_labels(plot3_ring_levels(axes_style.ring_step, layout.scale),
            (radius, phi) -> cylinder_cube_point(radius, phi, -half),
            axes_style.ring_step, axes_style.label, style, projection, projection_matrix)
    end

    if axes_style.show_spokes && axes_style.show_spoke_labels
        centre = surface_project_cube(projection, (0.0f0, 0.0f0, -half))
        for phi in axes_style.spoke_angles
            plot3_angle_within(phi, layout.phi_limits) || continue
            draw_plot3_label_beyond(plot3_angle_label(phi, axes_style.angle_label_format),
                cylinder_cube_point(1.0f0, phi, -half), centre, style.label_color, style,
                projection, projection_matrix)
        end
    end

    draw_plot3_arrow_labels(elements, layout.axes, style, projection, projection_matrix)

    axes_style.show_tick_labels || return
    # The wall's leftmost upright on screen, over the azimuths shown.
    low, high = layout.phi_limits
    edge_phi = low
    edge_x = Inf32
    for step in 0:PLOT3_CURVE_SEGMENTS
        phi = low + (high - low) * Float32(step) / Float32(PLOT3_CURVE_SEGMENTS)
        projected = surface_project_cube(projection, cylinder_cube_point(1.0f0, phi, 0.0f0))
        if projected[1] < edge_x
            edge_x = projected[1]
            edge_phi = phi
        end
    end

    font = get_default_font()
    tick_batch = LineBatch()
    step = length(layout.ticks) >= 2 ? layout.ticks[2] - layout.ticks[1] : nothing
    for tick in layout.ticks
        z = cylindrical_box_z(layout, tick)
        abs(z) <= half + 1.0f-4 || continue
        anchor = surface_project_cube(projection, cylinder_cube_point(1.0f0, edge_phi, z))
        add_line!(tick_batch, Point2f[anchor, Point2f(anchor[1] - SURFACE_TICK_LENGTH, anchor[2])],
            axes_style.axis_color, axes_style.axis_width, SOLID)
        draw_text_anchored(font,
            tick_label(axes_style.z_tick_format, Float64(tick), style.tick_significant_digits; step=step),
            anchor[1] - SURFACE_TICK_LENGTH - SURFACE_TICK_LABEL_GAP, anchor[2],
            style.label_size_points, projection_matrix, style.label_color; anchor_x=:right, anchor_y=:middle)
    end
    draw_lines(current_backend(), tick_batch, projection_matrix; anti_aliasing_width=style.anti_aliasing_width)

    if !isempty(axes_style.z_label)
        top = surface_project_cube(projection, cylinder_cube_point(1.0f0, edge_phi, half))
        draw_text_anchored(font, axes_style.z_label, top[1], top[2] - style.label_size_points,
            style.label_size_points, projection_matrix, style.label_color; anchor_x=:center, anchor_y=:bottom)
    end
    return
end

# ── CylindricalPlot: a Plot3 with these axes ──────────────────────────────────

"""
    cylindrical_state(; r_min, r_max, auto_scale, phi_limits, z_limits, z_aspect, azimuth,
        elevation, zoom, show_mesh=false, max_cells, cache_id) -> Plot3State

A `Plot3State` with `CylindricalAxes` and a three-quarter view from a little above.
"""
function cylindrical_state(;
    r_min::Real=0.0f0, r_max::Real=1.0f0, auto_scale::Bool=true,
    phi_limits::Tuple{Real,Real}=PLOT3_FULL_PHI, z_limits::Union{Nothing,Tuple{Real,Real}}=nothing,
    z_aspect::Real=1.0f0,
    azimuth::Real=-1.05f0, elevation::Real=0.45f0, zoom::Real=1.0f0,
    show_mesh::Bool=false, max_cells::Integer=SURFACE_DEFAULT_MAX_CELLS,
    cache_id::UInt64=rand(UInt64)
)::Plot3State
    return Plot3State(; azimuth, elevation, zoom, show_mesh, max_cells, cache_id,
        axes=CylindricalAxes(; r_min, r_max, auto_scale, phi_limits, z_limits, z_aspect))
end

"""
    cylindrical_style(; label, ring_step, z_label, kwargs...) -> Plot3Style

A `Plot3Style` with a `CylindricalAxesStyle`: `CylindricalAxesStyle`'s keywords go to the axes' look,
the rest (`background_color`, `shading`, …) to the plot's.
"""
function cylindrical_style(; background_color=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    mesh_color=Vec4{Float32}(0.15f0, 0.15f0, 0.18f0, 0.35f0), mesh_width=0.8f0,
    label_color=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 1.0f0), label_size_points=11.0f0,
    shading=0.45f0, tick_significant_digits=3, anti_aliasing_width=1.5f0, axes_kwargs...)::Plot3Style
    return Plot3Style(; background_color, mesh_color, mesh_width, label_color, label_size_points,
        shading, tick_significant_digits, anti_aliasing_width,
        axes_style=CylindricalAxesStyle(; axes_kwargs...))
end

"""
    CylindricalPlot(elements, style=cylindrical_style(), state=cylindrical_state(), on_state_change)

A polar plot extruded along z: a value drawn as a distance from the z axis against azimuth, with z
an ordinary linear axis — polar cuts stacked over frequency, time or elevation. It is a `Plot3` with
`CylindricalAxes`.

Give the cuts as `Line3Element`s (or points as `Scatter3Element`s) in `coords=:cylindrical`, each
point (ρ, φ, z) with ρ the value: it is drawn through the radial scale, `r_min` on the axis and
`r_max` on the wall. Cartesian points are in units of the wall across (1 is `r_max`) and the data's
own units up.

The scale zooms with `PolarPlot`'s gestures — **Ctrl/Cmd + scroll** the outer limit,
**Ctrl/Cmd + Shift + scroll** the inner one, the value on the axis — and the camera moves as every 3D
plot's does; a double-click fits it and hands the scale back to auto-scaling.

# Example
```julia
phi = range(0, 2π, length=181)
cuts = [Line3Element([Point3f(10log10(max(cos(p)^2, 1e-3)) - 0.5f, p, f) for p in phi];
            coords=:cylindrical) for f in 1:5]

CylindricalPlot(cuts, cylindrical_style(; label="dB", z_label="GHz"),
    cylindrical_state(; r_min=-30, r_max=0, auto_scale=false))
```
"""
CylindricalPlot(elements::Vector{<:AbstractPlotElement}, style::Plot3Style=cylindrical_style(),
    state::Plot3State=cylindrical_state(), on_state_change=(new_state) -> nothing)::Plot3View =
    Plot3(elements, style, state, on_state_change)
