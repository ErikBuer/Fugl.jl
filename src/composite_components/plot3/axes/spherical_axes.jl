# ── SphericalAxes: a shell, rings and spokes around a radius that is a scale ──

"""
What a `SphericalAxes` decides before drawing: the area, the radial scale on screen, and the
directions shown — what the patterns cover, clipped to the axes' view limits.
"""
struct SphericalAxesLayout
    area::Rectangle
    scale::Tuple{Float32,Float32}
    theta_limits::Tuple{Float32,Float32}
    phi_limits::Tuple{Float32,Float32}
    axes::SphericalAxes
end

"""
    plot3_angular_extent(elements) -> (theta_range, phi_range)

The directions the patterns cover between them — the union of their own ranges, or the whole sphere
when there are none. This is what the graticule is drawn over, so a half-sphere pattern gets a
half-sphere of shell rather than a full one with nothing in the bottom of it.
"""
function plot3_angular_extent(elements::Vector{<:AbstractPlotElement})
    theta_low, theta_high = Inf32, -Inf32
    phi_low, phi_high = Inf32, -Inf32
    found = false
    for element in elements
        element isa PatternElement || continue
        element.muted && continue
        found = true
        theta_low = min(theta_low, minimum(element.theta_range))
        theta_high = max(theta_high, maximum(element.theta_range))
        phi_low = min(phi_low, minimum(element.phi_range))
        phi_high = max(phi_high, maximum(element.phi_range))
    end
    found || return (PLOT3_FULL_THETA, PLOT3_FULL_PHI)
    return ((theta_low, theta_high), (phi_low, phi_high))
end

"""
    plot3_range_overlap(a, b) -> Union{Nothing,Tuple{Float32,Float32}}

The part of `a` that is also in `b`, or `nothing` when they do not meet.
"""
function plot3_range_overlap(a::Tuple{Float32,Float32}, b::Tuple{Float32,Float32})
    low = max(min(a[1], a[2]), min(b[1], b[2]))
    high = min(max(a[1], a[2]), max(b[1], b[2]))
    low < high || return nothing
    return (low, high)
end

"""
    spherical_display_angles(axes, elements) -> (theta_range, phi_range)

The directions actually drawn: what the data covers, clipped to what the axes ask for. A view limit
outside the data is reported as an empty extent, so the plot draws its graticule and no pattern
rather than drawing the wrong thing.
"""
function spherical_display_angles(axes::SphericalAxes, elements::Vector{<:AbstractPlotElement})
    data_theta, data_phi = plot3_angular_extent(elements)
    theta = plot3_range_overlap(data_theta, axes.theta_limits)
    phi = plot3_range_overlap(data_phi, axes.phi_limits)
    return (theta === nothing ? (0.0f0, 0.0f0) : theta, phi === nothing ? (0.0f0, 0.0f0) : phi)
end

"""
Room beside the shell for the ring labels — enough for "-40 dB" at the label size, which is what the
widest of them is.
"""
spherical_ring_label_margin(style::Plot3Style)::Float32 = 4.0f0 * style.label_size_points

function plot3_axes_layout(axes::SphericalAxes, axes_style::SphericalAxesStyle, style::Plot3Style,
    elements::Vector{<:AbstractPlotElement}, x::Float32, y::Float32, width::Float32, height::Float32)

    theta_limits, phi_limits = spherical_display_angles(axes, elements)
    # Room for the ring labels, written just outside the shell on the right, and for the spoke
    # labels, a label's height beyond the shell on whichever side their spoke points.
    spoke_room = axes_style.show_spokes && axes_style.show_spoke_labels ? 1.5f0 * style.label_size_points : 0.0f0
    ring_room = axes_style.show_rings && axes_style.show_ring_labels ? spherical_ring_label_margin(style) : 0.0f0
    inset_x = max(spoke_room, ring_room)
    area = Rectangle(x + inset_x, y + spoke_room, width - 2.0f0 * inset_x, height - 2.0f0 * spoke_room)
    (area.width > 0.0f0 && area.height > 0.0f0) || return nothing
    return SphericalAxesLayout(area, (axes.r_min, axes.r_max), theta_limits, phi_limits, axes)
end

"""
    fit_pattern_projection(area; azimuth, elevation, zoom, theta_limits, phi_limits) -> SurfaceProjection

A camera that places the drawn part of the shell inside `area`.

A whole ball has the same silhouette from every angle; a *part* of one does not — half a sphere seen
edge-on is a half-disc and seen from above is a disc — so the fit is measured over the extent the
patch actually projects to (`fit_plot3_points`). Without it a hemisphere is drawn into the top half
of the frame with the empty bottom half reserved for nothing.

The patch is sampled on its surface (`r = 1` over the shown angles) together with the origin, which
between them bound everything drawn: a pattern is star-shaped about the origin, so every point of it
lies on a segment from the origin to the shell. The data ranges are (−1, 1) on every axis and the box
is a cube, so data space is the unit shell and the mapping is isotropic.
"""
function fit_pattern_projection(area::Rectangle;
    azimuth::Float32, elevation::Float32, zoom::Float32=1.0f0,
    theta_limits::Tuple{Float32,Float32}=PLOT3_FULL_THETA,
    phi_limits::Tuple{Float32,Float32}=PLOT3_FULL_PHI)::SurfaceProjection

    points = NTuple{3,Float32}[(0.0f0, 0.0f0, 0.0f0)]
    for theta_step in 0:PLOT3_FIT_SAMPLES, phi_step in 0:PLOT3_FIT_SAMPLES
        theta = theta_limits[1] + (theta_limits[2] - theta_limits[1]) * Float32(theta_step) / Float32(PLOT3_FIT_SAMPLES)
        phi = phi_limits[1] + (phi_limits[2] - phi_limits[1]) * Float32(phi_step) / Float32(PLOT3_FIT_SAMPLES)
        push!(points, pattern_cube_point(1.0f0, theta, phi))
    end
    unit = (-1.0f0, 1.0f0)
    return fit_plot3_points(area, azimuth, elevation, zoom, points, unit, unit, unit, SURFACE_BOX_SPAN)
end

plot3_axes_fit(layout::SphericalAxesLayout, azimuth::Float32, elevation::Float32, zoom::Float32)::SurfaceProjection =
    fit_pattern_projection(layout.area; azimuth=azimuth, elevation=elevation, zoom=zoom,
        theta_limits=layout.theta_limits, phi_limits=layout.phi_limits)

"""
The polar angle the rings and spokes are drawn at — the equator, unless the view does not reach it,
in which case the edge of what is shown. A hemisphere cut at θ = π/2 keeps its rings on the equator;
a narrower cone has no equator, and rings hanging in the middle of nothing would be worse than rings
at the rim of what is drawn.
"""
pattern_equator_angle(theta_limits::Tuple{Float32,Float32})::Float32 =
    clamp(Float32(π) / 2.0f0, theta_limits[1], theta_limits[2])

"""
The graticule: a shell of meridians and parallels for orientation, rings of constant value in the
equatorial plane to read a level off, and spokes through the centre at the azimuths worth naming.

All of it is drawn **over the directions being shown** rather than over the whole sphere: half a
sphere of pattern in a whole sphere of wireframe reads as a pattern with its bottom half missing.
Everything is pushed as segments carrying their own depth, so the pattern occludes the graticule
wherever it is in front of it.
"""
function collect_plot3_axes_primitives!(primitives::Vector{Plot3Primitive}, layout::SphericalAxesLayout,
    axes_style::SphericalAxesStyle, ::Plot3Style, projection::SurfaceProjection)

    theta_low, theta_high = layout.theta_limits
    phi_low, phi_high = layout.phi_limits
    theta_span = theta_high - theta_low
    phi_span = phi_high - phi_low

    if axes_style.show_shell && theta_span > 0.0f0 && phi_span > 0.0f0
        for meridian in 0:(axes_style.meridian_count-1)
            phi = phi_low + phi_span * Float32(meridian) / Float32(max(axes_style.meridian_count, 1))
            push_plot3_curve!(primitives, projection, axes_style.shell_color, axes_style.shell_width,
                step -> pattern_cube_point(1.0f0, theta_low + theta_span * step, phi))
        end
        for parallel in 1:axes_style.parallel_count
            theta = theta_low + theta_span * Float32(parallel) / Float32(axes_style.parallel_count + 1)
            push_plot3_curve!(primitives, projection, axes_style.shell_color, axes_style.shell_width,
                step -> pattern_cube_point(1.0f0, theta, phi_low + phi_span * step))
        end
    end

    equator = pattern_equator_angle(layout.theta_limits)
    if axes_style.show_rings
        for (_, radius) in plot3_ring_levels(axes_style.ring_step, layout.scale)
            radius > 0.0f0 || continue
            push_plot3_curve!(primitives, projection, axes_style.ring_color, axes_style.ring_width,
                step -> pattern_cube_point(radius, equator, phi_low + phi_span * step))
        end
    end

    if axes_style.show_spokes
        for phi in axes_style.spoke_angles
            plot3_angle_within(phi, layout.phi_limits) || continue
            # Straight out from the centre, so they cross at the origin and read as the axes of the
            # plane the rings are in.
            push_plot3_curve!(primitives, projection, axes_style.spoke_color, axes_style.spoke_width,
                step -> pattern_cube_point(step, equator, phi))
        end
    end
    return primitives
end

"""
The ring values, the spokes' azimuths and the arrows' names — drawn after the data, outside the
depth order, the same concession the box makes for its tick labels: a name hidden behind a lobe
names nothing.
"""
function draw_plot3_axes_labels(layout::SphericalAxesLayout, axes_style::SphericalAxesStyle,
    style::Plot3Style, elements::Vector{<:AbstractPlotElement}, projection::SurfaceProjection,
    projection_matrix::Mat4{Float32})

    if axes_style.show_rings && axes_style.show_ring_labels
        draw_plot3_ring_labels(plot3_ring_levels(axes_style.ring_step, layout.scale),
            (radius, phi) -> pattern_cube_point(radius, Float32(π) / 2.0f0, phi),
            axes_style.ring_step, axes_style.label, style, projection, projection_matrix)
    end

    if axes_style.show_spokes && axes_style.show_spoke_labels
        equator = pattern_equator_angle(layout.theta_limits)
        centre = surface_project_cube(projection, (0.0f0, 0.0f0, 0.0f0))
        for phi in axes_style.spoke_angles
            plot3_angle_within(phi, layout.phi_limits) || continue
            draw_plot3_label_beyond(plot3_angle_label(phi, axes_style.angle_label_format),
                pattern_cube_point(1.0f0, equator, phi), centre, style.label_color, style,
                projection, projection_matrix)
        end
    end

    draw_plot3_arrow_labels(elements, layout.axes, style, projection, projection_matrix)
    return
end

# ── SphericalPlot: a Plot3 with these axes ────────────────────────────────────

"""
    spherical_state(; r_min, r_max, auto_scale, theta_limits, phi_limits, azimuth, elevation, zoom,
        show_mesh=false, max_cells, cache_id) -> Plot3State

A `Plot3State` with `SphericalAxes` and the camera defaults a pattern wants: facet outlines off (at
the facet count a lobe needs, outlining every facet is a wash of grey over the colour) and a
three-quarter view from a little above.
"""
function spherical_state(;
    r_min::Real=0.0f0, r_max::Real=1.0f0, auto_scale::Bool=true,
    theta_limits::Tuple{Real,Real}=PLOT3_FULL_THETA, phi_limits::Tuple{Real,Real}=PLOT3_FULL_PHI,
    azimuth::Real=-1.05f0, elevation::Real=0.45f0, zoom::Real=1.0f0,
    show_mesh::Bool=false, max_cells::Integer=SURFACE_DEFAULT_MAX_CELLS,
    cache_id::UInt64=rand(UInt64)
)::Plot3State
    return Plot3State(; azimuth, elevation, zoom, show_mesh, max_cells, cache_id,
        axes=SphericalAxes(; r_min, r_max, auto_scale, theta_limits, phi_limits))
end

"""
    spherical_style(; label, ring_step, kwargs...) -> Plot3Style

A `Plot3Style` with a `SphericalAxesStyle`: `SphericalAxesStyle`'s keywords go to the axes' look,
the rest (`background_color`, `shading`, …) to the plot's.
"""
function spherical_style(; background_color=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    mesh_color=Vec4{Float32}(0.15f0, 0.15f0, 0.18f0, 0.35f0), mesh_width=0.8f0,
    label_color=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 1.0f0), label_size_points=11.0f0,
    shading=0.45f0, tick_significant_digits=3, anti_aliasing_width=1.5f0, axes_kwargs...)::Plot3Style
    return Plot3Style(; background_color, mesh_color, mesh_width, label_color, label_size_points,
        shading, tick_significant_digits, anti_aliasing_width,
        axes_style=SphericalAxesStyle(; axes_kwargs...))
end

"""
    SphericalPlot(elements, style=spherical_style(), state=spherical_state(), on_state_change)

A quantity drawn as a radius in every direction — `PolarPlot`'s third dimension, and the plot a
radiation pattern is read on. It is a `Plot3` with `SphericalAxes`: the reading is the same as the
polar plot's — how far out, in which direction — and so is the furniture: a shell of meridians and
parallels, rings of constant value to read a level off, and spokes naming the principal azimuths.

Draw `PatternElement`s on it; any other 3D element goes in too — a scatter marking the peak in
`coords=:spherical` at its gain, arrows to directions, a second pattern tilted by a `frame`.
Cartesian points are in units of the shell (1 is `r_max`).

# The unit is the caller's

Nothing here is decibels and nothing is gain — `PatternElement` holds values, `SphericalAxes` holds
the radial limits they are read between, and `SphericalAxesStyle.label` names the unit, exactly as
`PolarPlot` leaves `r_min`/`r_max` to whoever knows what the numbers are. On a linear radius a
sidelobe 20 dB down is a hundredth of the main lobe and invisible, which is why antenna work picks a
dB scale with the inner limit a fixed depth below the peak; that is a decision about the data.

# Reading it, and zooming it

The shell is `r_max` and the origin is `r_min`; the rings between them sit on round multiples of
`ring_step`, and a pattern is coloured by the same scale. The scale is zoomed with `PolarPlot`'s
gestures: **Ctrl/Cmd + scroll** moves the outer limit, **Ctrl/Cmd + Shift + scroll** the inner one
(how far down the pattern is followed before it collapses to the origin). The camera moves as every
3D plot's does; a double-click fits it and hands the scale back to auto-scaling.

# Part of a sphere

Most arrays, and anything over a ground plane, are only defined over half a sphere. An element says
so in its own `theta_range`/`phi_range` and is drawn as that much, with the graticule following it.
`SphericalAxes`' `theta_limits`/`phi_limits` restrict the *view* further.

# Example
```julia
theta = range(0, π/2, length=90)     # a half sphere, as an array over a ground plane is
phi = range(0, 2π, length=180)       # ends inclusive, which is what closes the shell
gain_dbi = [14.2 + 20 * log10(max(cos(t)^2, 1e-3)) for t in theta, p in phi]

SphericalPlot([PatternElement(gain_dbi; theta_range=(0, π/2))],
    spherical_style(; label="dBi", ring_step=10),
    spherical_state(; r_min=-25, r_max=15, auto_scale=false))
```
"""
SphericalPlot(elements::Vector{<:AbstractPlotElement}, style::Plot3Style=spherical_style(),
    state::Plot3State=spherical_state(), on_state_change=(new_state) -> nothing)::Plot3View =
    Plot3(elements, style, state, on_state_change)
