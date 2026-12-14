include("pattern_element.jl")
include("pattern_style.jl")
include("pattern_state.jl")

struct PatternPlotView <: AbstractView
    elements::Vector{AbstractPlotElement}
    state::PatternState
    style::PatternStyle
    on_state_change::StateCallback{PatternState}
end

"""
    PatternPlot(elements, style, state, on_state_change)

A directional pattern in three dimensions: a quantity drawn as a radius in every direction.

Think of it as the polar plot's third dimension. The reading is the same — how far out the surface
is, in which direction — and so is the furniture: a shell of meridians and parallels for
orientation, rings of constant value to read a level off, and spokes through the centre naming the
principal azimuths. What differs from `SurfacePlot` is only what the geometry *means*; the camera,
the drag that turns it, and the one-mesh draw are shared.

# The unit is the caller's

Nothing here is decibels and nothing is gain — `PatternElement` holds values, `PatternState` holds
the radial limits they are read between, and `PatternStyle.label` names the unit, exactly as
`PolarPlot` leaves `r_min`/`r_max` to whoever knows what the numbers are. A pattern in dBi and one
in volts per metre are the same component with different limits.

The choice of scale is worth making deliberately: on a linear radius a sidelobe 20 dB down is a
hundredth of the main lobe and invisible, which is why antenna work is conventionally drawn on a
decibel scale with the inner limit a fixed depth below the peak. That is a decision about the data,
which is why it lives with the caller.

# Reading it, and zooming it

The shell is `r_max` and the origin is `r_min`; the rings between them sit on round multiples of
`PatternStyle.ring_step`, and the pattern is coloured by the same scale. The scale is zoomed the
way `PolarPlot`'s radial axis is, with the same two gestures:

- **Ctrl/Cmd + scroll** moves the outer limit — "zoom the scale".
- **Shift + scroll** moves the inner limit — how far down the pattern is followed before it
  collapses to the origin.

Plain scroll is left alone, so a pattern inside a scrolling page does not eat the page's wheel.
Left-press and drag turns it, and `on_state_change` is handed the new state; the caller owns it, as
every other plot here does.

# Part of a sphere

Most arrays, and anything over a ground plane, are only defined over half a sphere. An element says
so in its own `theta_range`/`phi_range` and is drawn as that much, with the graticule following it.
`PatternState`'s `theta_limits`/`phi_limits` restrict the *view* further, for looking at one
hemisphere or one quadrant of data that covers more.

# Example
```julia
theta = range(0, π/2, length=90)     # a half sphere, as an array over a ground plane is
phi = range(0, 2π, length=180)       # ends inclusive, which is what closes the shell
gain_dbi = [14.2 + 20 * log10(max(cos(t)^2, 1e-3)) for t in theta, p in phi]

PatternPlot([PatternElement(gain_dbi; theta_range=(0, π/2))],
    PatternStyle(; label="dBi", ring_step=10.0f0),
    PatternState(; r_min=-25.0f0, r_max=15.0f0, auto_scale=false))
```
"""
function PatternPlot(
    elements::Vector{<:AbstractPlotElement},
    style::PatternStyle=PatternStyle(),
    state::PatternState=PatternState(),
    on_state_change=(new_state) -> nothing
)::PatternPlotView
    return PatternPlotView(Vector{AbstractPlotElement}(elements), state, style,
        wrap_callback(StateCallback{PatternState}, on_state_change))
end

measure(view::PatternPlotView)::Tuple{Float32,Float32} = (Inf32, Inf32)

apply_layout(view::PatternPlotView, x::Float32, y::Float32, width::Float32, height::Float32) =
    (x, y, width, height)

function interpret_view(
    view::PatternPlotView,
    x_points::Float32,
    y_points::Float32,
    width_points::Float32,
    height_points::Float32,
    projection_matrix::Mat4{Float32},
    cursor_position::Point2f,
    window_size::Size
)
    # A vector backend has no texture to cache or blit, and content rendered into the cache's
    # framebuffer would land at that framebuffer's origin. Draw straight to the destination
    # instead (see `vector_output`).
    if vector_output(current_backend())
        draw_plot_background(view.style.background_color, x_points, y_points, width_points, height_points, projection_matrix)
        render_pattern_content(view, x_points, y_points, width_points, height_points, projection_matrix)
        return
    end

    scale_factor = render_scale()
    cache_width_pixels, cache_height_pixels = render_cache_pixel_size(width_points, height_points, scale_factor)
    (cache_width_pixels > 0 && cache_height_pixels > 0) || return

    cache = get_render_cache(view.state.camera.cache_id)
    content_hash = hash((view.elements, view.state, view.style))
    bounds_pixels = (x_points * scale_factor, y_points * scale_factor,
        Float32(cache_width_pixels), Float32(cache_height_pixels))

    if should_invalidate_cache(cache, content_hash, bounds_pixels) || !cache.is_valid
        if cache.framebuffer === nothing || cache.cache_width != cache_width_pixels || cache.cache_height != cache_height_pixels
            (framebuffer, color_texture, depth_texture) = create_render_framebuffer(cache_width_pixels, cache_height_pixels; with_depth=false)
            update_cache!(cache, framebuffer, color_texture, depth_texture, content_hash, bounds_pixels)
        else
            update_cache!(cache, cache.framebuffer, cache.color_texture, cache.depth_texture, content_hash, bounds_pixels)
        end

        render_pattern_plot_to_framebuffer(view, cache, width_points, height_points, projection_matrix)
    end

    if cache.is_valid && cache.color_texture !== nothing
        draw_cached_texture(current_backend(), cache.color_texture, x_points, y_points, width_points, height_points, projection_matrix)
    end
end

function render_pattern_plot_to_framebuffer(
    view::PatternPlotView,
    cache::RenderCache,
    width_points::Float32,
    height_points::Float32,
    projection_matrix::Mat4{Float32}
)
    push_framebuffer!(cache.framebuffer)
    push_viewport!(Int32(0), Int32(0), cache.cache_width, cache.cache_height)

    try
        background = view.style.background_color
        clear_color_buffer(background[1], background[2], background[3], background[4]; depth=true)

        framebuffer_projection = get_orthographic_matrix(0.0f0, width_points, height_points, 0.0f0, -1.0f0, 1.0f0)
        render_pattern_content(view, 0.0f0, 0.0f0, width_points, height_points, framebuffer_projection)
    finally
        pop_viewport!()
        pop_framebuffer!()
    end
end

"""
    fit_pattern_projection(area; azimuth, elevation, zoom, theta_limits, phi_limits) -> SurfaceProjection

A camera that places the drawn part of the shell inside `area`.

A whole ball has the same silhouette from every angle, and fitting one is a division. A *part* of a
ball does not: half a sphere seen edge-on is a half-disc and seen from above is a disc, so the fit
is measured the way `fit_surface_projection` measures its box — over the extent the geometry
actually projects to, recentred on that extent. Without it a hemisphere is drawn into the top half
of the frame with the empty bottom half reserved for nothing.

The patch is sampled on its surface (`r = 1` over the shown angles) together with the origin, which
between them bound everything drawn: the pattern is star-shaped about the origin, so every point of
it lies on a segment from the origin to the shell.

The projection's three data ranges are the unit cube the shell is inscribed in. Nothing reads them
(a pattern builds its box coordinates directly, isotropically — see `pattern_cube_point`); they are
filled so the shared projection type means the same thing in both families.
"""
function fit_pattern_projection(area::Rectangle;
    azimuth::Float32, elevation::Float32, zoom::Float32=1.0f0,
    theta_limits::Tuple{Float32,Float32}=PATTERN_FULL_THETA,
    phi_limits::Tuple{Float32,Float32}=PATTERN_FULL_PHI)::SurfaceProjection

    right, up, view = surface_view_axes(azimuth, elevation)

    minimum_u, maximum_u = Inf32, -Inf32
    minimum_v, maximum_v = Inf32, -Inf32

    function measure_point(point::NTuple{3,Float32})
        u = point[1] * right[1] + point[2] * right[2] + point[3] * right[3]
        v = point[1] * up[1] + point[2] * up[2] + point[3] * up[3]
        minimum_u = min(minimum_u, u)
        maximum_u = max(maximum_u, u)
        minimum_v = min(minimum_v, v)
        maximum_v = max(maximum_v, v)
    end

    measure_point((0.0f0, 0.0f0, 0.0f0))
    for theta_step in 0:PATTERN_FIT_SAMPLES, phi_step in 0:PATTERN_FIT_SAMPLES
        theta = theta_limits[1] + (theta_limits[2] - theta_limits[1]) * Float32(theta_step) / Float32(PATTERN_FIT_SAMPLES)
        phi = phi_limits[1] + (phi_limits[2] - phi_limits[1]) * Float32(phi_step) / Float32(PATTERN_FIT_SAMPLES)
        measure_point(pattern_cube_point(1.0f0, theta, phi))
    end

    span_u = max(maximum_u - minimum_u, eps(Float32))
    span_v = max(maximum_v - minimum_v, eps(Float32))
    scale = zoom * min(area.width / span_u, area.height / span_v)

    return SurfaceProjection(
        area.x + area.width / 2.0f0 - scale * (minimum_u + maximum_u) / 2.0f0,
        area.y + area.height / 2.0f0 + scale * (minimum_v + maximum_v) / 2.0f0,
        scale, right, up, view,
        (-1.0f0, 1.0f0), (-1.0f0, 1.0f0), (-1.0f0, 1.0f0), SURFACE_BOX_SPAN, area)
end

"""
How finely the shown part of the shell is sampled per axis when fitting it to the frame. Coarse on
purpose: this measures a smooth patch's silhouette, and a few hundred points settle it to well
under a pixel.
"""
const PATTERN_FIT_SAMPLES = 24


const PatternPrimitive = Plot3Primitive

pattern_facet(depth::Float32, corners::NTuple{4,Point2f}, color::Vec4{Float32}) =
    plot3_quad(depth, corners[1], corners[2], corners[3], corners[4], color)

pattern_segment(depth::Float32, from::Point2f, to::Point2f, width::Float32, color::Vec4{Float32}) =
    plot3_segment(depth, from, to, width, color)

function render_pattern_content(
    view::PatternPlotView,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32,
    projection_matrix::Mat4{Float32}
)
    style = view.style
    camera = view.state.camera
    r_min, r_max = pattern_display_range(view.state, view.elements)
    theta_limits, phi_limits = pattern_display_angles(view.state, view.elements)

    # Room for the ring labels, written just outside the shell on the right, and for the spoke
    # labels, a label's height beyond the shell on whichever side their spoke points.
    spoke_room = style.show_spokes && style.show_spoke_labels ? 1.5f0 * style.label_size_points : 0.0f0
    ring_room = style.show_rings && style.show_ring_labels ? pattern_label_margin(style) : 0.0f0
    inset_x = max(spoke_room, ring_room)
    area = Rectangle(x + inset_x, y + spoke_room,
        width - 2.0f0 * inset_x, height - 2.0f0 * spoke_room)
    (area.width > 0.0f0 && area.height > 0.0f0) || return

    projection = fit_pattern_projection(area;
        azimuth=camera.azimuth, elevation=camera.elevation, zoom=camera.zoom,
        theta_limits=theta_limits, phi_limits=phi_limits)

    primitives = PatternPrimitive[]
    collect_pattern_graticule!(primitives, projection, style, (r_min, r_max), theta_limits, phi_limits)
    light = surface_light_direction(projection)
    for element in view.elements
        element isa PatternElement || continue
        element.muted && continue
        collect_pattern_facets!(primitives, element, projection, camera, style, light,
            r_min, r_max, theta_limits, phi_limits)
    end

    # Arrows last into the list and, being sorted with everything else, occluded by whatever is in
    # front of them.
    for element in view.elements
        element isa Vector3Element || continue
        collect_vector3_arrows!(primitives, element, projection, light, style.shading, pattern_vector_cube)
    end

    # Stable, for the same reason `build_surface_mesh`'s is: a facet's mesh lines are pushed after
    # the facet they outline and at its depth, and an unstable sort would drop some of them behind
    # their own fills.
    sort!(primitives; by=primitive -> primitive.depth, alg=MergeSort)

    mesh = TriangleMesh()
    for primitive in primitives
        emit_plot3_primitive!(mesh, primitive)
    end
    draw_triangle_mesh(current_backend(), mesh, projection_matrix)

    draw_pattern_ring_labels(view, projection, projection_matrix, (r_min, r_max))
    draw_pattern_spoke_labels(view, projection, projection_matrix, phi_limits)
    draw_pattern_direction_labels(view, projection, projection_matrix)
    return
end

"""
Width reserved beside the shell for the ring labels — enough for "-40 dB" at the label size, which
is what the widest of them is.
"""
pattern_label_margin(style::PatternStyle)::Float32 = 4.0f0 * style.label_size_points

# ── The pattern itself ────────────────────────────────────────────────────────

"""
The facets of one pattern, projected, coloured, shaded and culled.

**Back faces are dropped before anything else.** A height field seen from outside its box has an
exact back-to-front order and needs no culling; a closed shell does not — half of it is the inside,
facing away, and drawing that half is both wasted work and, wherever the depth sort is approximate,
the wrong answer painted over the right one. What is left is sorted with everything else, which
handles the rest: a sidelobe in front of the main lobe.

The outward direction is taken from the facet's own centre rather than from the winding of its
corners, because the surface is star-shaped about the origin — every ray from the origin leaves it
exactly once — so "away from the origin" *is* "outward", whichever way round the parametrisation
happens to run. A facet whose centre sits on the origin (a null) has no outward direction to speak
of and is kept rather than guessed at.
"""
function collect_pattern_facets!(primitives::Vector{PatternPrimitive}, element::PatternElement,
    projection::SurfaceProjection, camera::SurfaceState, style::PatternStyle,
    light::NTuple{3,Float32}, r_min::Float32, r_max::Float32,
    theta_limits::Tuple{Float32,Float32}, phi_limits::Tuple{Float32,Float32})

    theta_count, phi_count = size(element.values)
    (theta_count >= 2 && phi_count >= 2) || return primitives

    theta_indices, theta_angles = pattern_sample_angles(element.theta_range, theta_count, camera.max_cells)
    phi_indices, phi_angles = pattern_sample_angles(element.phi_range, phi_count, camera.max_cells)

    # The samples the view actually shows. Dropped whole rather than clipped: at the sampling a
    # pattern is drawn with, a cell is a degree or so, and a ragged edge a cell wide is a better
    # trade than clipping arithmetic on every facet. Kept as a list because the boundary of *this*
    # list is what the cut faces below close.
    theta_kept = [i for i in eachindex(theta_indices) if pattern_angle_in_limits(theta_angles[i], theta_limits)]
    phi_kept = [i for i in eachindex(phi_indices) if pattern_angle_in_limits(phi_angles[i], phi_limits)]
    (length(theta_kept) >= 2 && length(phi_kept) >= 2) || return primitives

    span = r_max - r_min
    span > 0.0f0 || (span = 1.0f0)

    sample_point(theta_slot, phi_slot) = pattern_cube_point(
        pattern_radius(element.values[theta_indices[theta_slot], phi_indices[phi_slot]], r_min, r_max),
        theta_angles[theta_slot], phi_angles[phi_slot])

    for theta_cell in 1:(length(theta_kept)-1), phi_cell in 1:(length(phi_kept)-1)
        theta_slot_low = theta_kept[theta_cell]
        theta_slot_high = theta_kept[theta_cell+1]
        phi_slot_low = phi_kept[phi_cell]
        phi_slot_high = phi_kept[phi_cell+1]

        theta_low_index = theta_indices[theta_slot_low]
        theta_high_index = theta_indices[theta_slot_high]
        phi_low_index = phi_indices[phi_slot_low]
        phi_high_index = phi_indices[phi_slot_high]

        theta_low = theta_angles[theta_slot_low]
        theta_high = theta_angles[theta_slot_high]
        phi_low = phi_angles[phi_slot_low]
        phi_high = phi_angles[phi_slot_high]

        values = (element.values[theta_low_index, phi_low_index],
            element.values[theta_high_index, phi_low_index],
            element.values[theta_high_index, phi_high_index],
            element.values[theta_low_index, phi_high_index])

        cube_corners = (
            pattern_cube_point(pattern_radius(values[1], r_min, r_max), theta_low, phi_low),
            pattern_cube_point(pattern_radius(values[2], r_min, r_max), theta_high, phi_low),
            pattern_cube_point(pattern_radius(values[3], r_min, r_max), theta_high, phi_high),
            pattern_cube_point(pattern_radius(values[4], r_min, r_max), theta_low, phi_high)
        )

        # Culled a triangle at a time, split along the diagonal `add_quad!` draws (1–3). A cell
        # pinching into a null is far from planar, and one of its halves can face the camera while
        # the other faces away; culling the cell whole dropped the visible half too, which is what
        # showed the background through the side of a lobe.
        first_visible = pattern_triangle_faces_viewer(cube_corners[1], cube_corners[2], cube_corners[3], projection.view)
        second_visible = pattern_triangle_faces_viewer(cube_corners[3], cube_corners[4], cube_corners[1], projection.view)
        (first_visible || second_visible) || continue

        # Coloured by value, not by radius: the same ordering, but the colour is something a
        # reader takes off the colormap and it has to mean the data's own unit.
        #
        # Averaged over the corners that *have* a value. A true null is `-Inf` — a dipole's axis,
        # the space behind a half-space element — and one such corner counted as the floor drags
        # the whole facet to the darkest colour the map has, so the ring of facets around a null
        # comes out as a dark blade rather than as the shading of the values actually there. The
        # geometry still pinches to the origin at that corner, which is what a null *is*; it is
        # only the colour that must not be invented.
        finite_count = count(isfinite, values)
        mean_value = finite_count == 0 ? r_min :
                     sum(value -> isfinite(value) ? value : 0.0f0, values) / finite_count
        normalized = clamp((mean_value - r_min) / span, 0.0f0, 1.0f0)
        red, green, blue = colormap_color(element.colormap, normalized)

        shade = surface_facet_shade(cube_corners, light, style.shading)
        color = Vec4{Float32}(red * shade, green * shade, blue * shade, 1.0f0)

        depths = (surface_depth_cube(projection, cube_corners[1]),
            surface_depth_cube(projection, cube_corners[2]),
            surface_depth_cube(projection, cube_corners[3]),
            surface_depth_cube(projection, cube_corners[4]))
        depth = sum(depths) / 4.0f0

        corners = (
            surface_project_cube(projection, cube_corners[1]),
            surface_project_cube(projection, cube_corners[2]),
            surface_project_cube(projection, cube_corners[3]),
            surface_project_cube(projection, cube_corners[4])
        )
        # Each half sorted at its own centre: a cell running from a null out to a lobe spans a
        # long way in depth, and its halves need not lie together in the order.
        first_visible && push!(primitives, plot3_triangle((depths[1] + depths[2] + depths[3]) / 3.0f0,
            corners[1], corners[2], corners[3], color))
        second_visible && push!(primitives, plot3_triangle((depths[3] + depths[4] + depths[1]) / 3.0f0,
            corners[3], corners[4], corners[1], color))

        # Outlines go in at the facet's own depth, so an edge is hidden by whatever hides its
        # facet. Off by default for a pattern (see `PatternState`): at the facet count a lobe needs
        # to keep its shape, every outline drawn is a grey wash over the colour.
        if camera.show_mesh
            for index in 1:4
                push!(primitives, pattern_segment(depth, corners[index], corners[mod1(index + 1, 4)],
                    style.mesh_width, style.mesh_color))
            end
        end
    end

    collect_pattern_cut_faces!(primitives, element, projection, style, light, r_min, r_max,
        theta_kept, phi_kept, theta_indices, phi_indices, theta_angles, phi_angles, sample_point)
    return primitives
end

"""
Whether a sampled angle is one of the directions the view shows.
"""
pattern_angle_in_limits(angle::Float32, limits::Tuple{Float32,Float32})::Bool =
    angle >= limits[1] - 1.0f-4 && angle <= limits[2] + 1.0f-4

"""
Close the pattern where it stops.

A pattern over part of a sphere is an open shell: at the edge of the data — most often θ = π/2, the
horizon of anything mounted over a ground plane — the surface simply ends, and since the facets
facing away from the viewer are culled, the eye looks straight in through the opening and out the
far side. What that reads as is lobes sliced off and hollow, which is the one thing in the picture
that is an artefact of the drawing rather than a fact about the antenna.

So every open edge is closed with the face the cut actually makes: a fan of triangles from the
origin out to the rim, in the plane of the boundary. The pattern then reads as a solid body cut by
that plane — which is what it is, since the pattern volume is everything from the origin out to
`r(θ, φ)`.

Four edges can be open — the two ends of each angular range — and each is skipped when that range
runs to its natural limit (θ to a pole, φ around a full turn), because there is nothing open there
to close.
"""
function collect_pattern_cut_faces!(primitives::Vector{PatternPrimitive}, element::PatternElement,
    projection::SurfaceProjection, style::PatternStyle, light::NTuple{3,Float32},
    r_min::Float32, r_max::Float32,
    theta_kept::Vector{Int}, phi_kept::Vector{Int},
    theta_indices::Vector{Int}, phi_indices::Vector{Int},
    theta_angles::Vector{Float32}, phi_angles::Vector{Float32},
    sample_point::Function)

    style.show_cut_faces || return primitives

    theta_low = theta_angles[first(theta_kept)]
    theta_high = theta_angles[last(theta_kept)]
    phi_low = phi_angles[first(phi_kept)]
    phi_high = phi_angles[last(phi_kept)]
    full_turn = abs((phi_high - phi_low) - 2.0f0 * Float32(π)) < 1.0f-3

    # A θ edge: the rim runs around φ at fixed θ, and the face lies in the cone of that θ. Its
    # outward normal is the direction θ increases in (or its negation at the low edge) — *not* the
    # radial direction the surface's own culling uses, which lies inside this face rather than
    # across it.
    function theta_edge(slot::Int, outward_sign::Float32)
        theta = theta_angles[slot]
        sin_theta, cos_theta = sincos(theta)
        phi_mid = (phi_low + phi_high) / 2.0f0
        normal = outward_sign .* (cos_theta * cos(phi_mid), cos_theta * sin(phi_mid), -sin_theta)
        rim = [sample_point(slot, phi_slot) for phi_slot in phi_kept]
        rim_values = [element.values[theta_indices[slot], phi_indices[phi_slot]] for phi_slot in phi_kept]
        push_pattern_cut_face!(primitives, element, projection, style, light,
            Float32.(normal), rim, rim_values, r_min, r_max)
    end

    # A φ edge: the rim runs along θ at fixed φ, and the face is the meridional half-plane there.
    function phi_edge(slot::Int, outward_sign::Float32)
        phi = phi_angles[slot]
        sin_phi, cos_phi = sincos(phi)
        normal = outward_sign .* (-sin_phi, cos_phi, 0.0f0)
        rim = [sample_point(theta_slot, slot) for theta_slot in theta_kept]
        rim_values = [element.values[theta_indices[theta_slot], phi_indices[slot]] for theta_slot in theta_kept]
        push_pattern_cut_face!(primitives, element, projection, style, light,
            Float32.(normal), rim, rim_values, r_min, r_max)
    end

    # The poles are not edges: the surface closes on itself there.
    theta_low > 1.0f-3 && theta_edge(first(theta_kept), -1.0f0)
    theta_high < Float32(π) - 1.0f-3 && theta_edge(last(theta_kept), 1.0f0)

    if !full_turn
        phi_edge(first(phi_kept), -1.0f0)
        phi_edge(last(phi_kept), 1.0f0)
    end
    return primitives
end

"""
One cut face: a fan from the origin to a rim, in one plane.

Planar, so the whole face shares an outward normal — which means one culling decision and one
shade for all of it, and it reads as the flat cross-section it is rather than as more curved
surface. Coloured from the rim's own values, so the cut is visibly part of the same pattern.
"""
function push_pattern_cut_face!(primitives::Vector{PatternPrimitive}, element::PatternElement,
    projection::SurfaceProjection, style::PatternStyle, light::NTuple{3,Float32},
    outward::NTuple{3,Float32}, rim::Vector{NTuple{3,Float32}}, rim_values::Vector{Float32},
    r_min::Float32, r_max::Float32)

    length(rim) >= 2 || return primitives

    view_dot = outward[1] * projection.view[1] + outward[2] * projection.view[2] +
               outward[3] * projection.view[3]
    view_dot > 0.0f0 || return primitives

    span = r_max - r_min
    span > 0.0f0 || (span = 1.0f0)

    lambert = abs(outward[1] * light[1] + outward[2] * light[2] + outward[3] * light[3])
    shade = (1.0f0 - style.shading) + style.shading * clamp(lambert, 0.0f0, 1.0f0)

    origin = (0.0f0, 0.0f0, 0.0f0)
    origin_point = surface_project_cube(projection, origin)
    origin_depth = surface_depth_cube(projection, origin)

    for index in 1:(length(rim)-1)
        near, far = rim[index], rim[index+1]

        mean_value = (isfinite(rim_values[index]) ? rim_values[index] : r_min) / 2.0f0 +
                     (isfinite(rim_values[index+1]) ? rim_values[index+1] : r_min) / 2.0f0
        normalized = clamp((mean_value - r_min) / span, 0.0f0, 1.0f0)
        red, green, blue = colormap_color(element.colormap, normalized)

        near_point = surface_project_cube(projection, near)
        far_point = surface_project_cube(projection, far)
        depth = (origin_depth + surface_depth_cube(projection, near) +
                 surface_depth_cube(projection, far)) / 3.0f0

        # A quad with its last corner on its first is the triangle the fan wants; the degenerate
        # half costs nothing and keeps one primitive type in the sorted list.
        push!(primitives, pattern_facet(depth, (origin_point, near_point, far_point, origin_point),
            Vec4{Float32}(red * shade, green * shade, blue * shade, 1.0f0)))
    end
    return primitives
end

"""
Whether a triangle's outer side is the one the camera can see.

The normal comes from the triangle's own winding, with the corner order `collect_pattern_facets!`
builds them in — and that order is the parametrisation's, so the sign is the *same for every
triangle on the surface*. `r(θ, φ)` is a radial graph, so the patch is consistently oriented and one
convention settles the whole shell.

It is asked of a triangle, not a cell: a cell is planar only where the pattern is smooth, and the
two halves of one pinching into a null can face opposite ways. Culling the cell on its diagonals'
normal dropped the visible half with the hidden one, and the pattern could be seen through.

An earlier version took the outward direction from the facet's centre instead, reasoning that a
star-shaped surface points away from the origin. True, and useless precisely where it matters: in a
deep null the surface *is* at the origin, the centre is a few thousandths of nothing, and its
direction is rounding noise. A triangle whose normal is exactly zero is degenerate and kept, since
it covers no pixels either way.
"""
function pattern_triangle_faces_viewer(a::NTuple{3,Float32}, b::NTuple{3,Float32},
    c::NTuple{3,Float32}, view::NTuple{3,Float32})::Bool
    edge_a = ntuple(index -> b[index] - a[index], 3)
    edge_b = ntuple(index -> c[index] - a[index], 3)
    normal = (
        edge_a[2] * edge_b[3] - edge_a[3] * edge_b[2],
        edge_a[3] * edge_b[1] - edge_a[1] * edge_b[3],
        edge_a[1] * edge_b[2] - edge_a[2] * edge_b[1]
    )

    facing = normal[1] * view[1] + normal[2] * view[2] + normal[3] * view[3]
    facing == 0.0f0 && return true
    return facing > 0.0f0
end

# ── The graticule ─────────────────────────────────────────────────────────────

"""
How finely a circle of the graticule is drawn. A curve here is a chain of straight segments, each
sorted into the depth order on its own, so this is both the smoothness of the circle and the
resolution at which the pattern can cut through it.
"""
const PATTERN_CURVE_SEGMENTS = 72

"""
Whether a cell spans directions the view is showing.

Tested on the whole cell, not its midpoint: a cell half outside the limit would otherwise be drawn
whole and stick out past the edge it is supposed to stop at.
"""
pattern_cell_within(low::Float32, high::Float32, limits::Tuple{Float32,Float32})::Bool =
    min(low, high) >= limits[1] - 1.0f-4 && max(low, high) <= limits[2] + 1.0f-4

"""
The graticule: a shell of meridians and parallels for orientation, rings of constant value in the
equatorial plane to read a level off, and spokes through the centre at the azimuths worth naming.

All of it is drawn **over the directions being shown** rather than over the whole sphere. Half a
sphere of pattern in a whole sphere of wireframe reads as a pattern with its bottom half missing;
half a sphere of each reads as a hemisphere, which is what it is.

Everything is pushed as segments carrying their own depth, so the graticule is occluded by the
pattern wherever the pattern is in front of it.
"""
function collect_pattern_graticule!(primitives::Vector{PatternPrimitive},
    projection::SurfaceProjection, style::PatternStyle, scale::Tuple{Float32,Float32},
    theta_limits::Tuple{Float32,Float32}, phi_limits::Tuple{Float32,Float32})

    theta_low, theta_high = theta_limits
    phi_low, phi_high = phi_limits
    theta_span = theta_high - theta_low
    phi_span = phi_high - phi_low

    if style.show_shell && theta_span > 0.0f0 && phi_span > 0.0f0
        for meridian in 0:(style.meridian_count-1)
            phi = phi_low + phi_span * Float32(meridian) / Float32(max(style.meridian_count, 1))
            push_pattern_curve!(primitives, projection, style.shell_color, style.shell_width,
                step -> pattern_cube_point(1.0f0, theta_low + theta_span * step, phi))
        end
        for parallel in 1:style.parallel_count
            theta = theta_low + theta_span * Float32(parallel) / Float32(style.parallel_count + 1)
            push_pattern_curve!(primitives, projection, style.shell_color, style.shell_width,
                step -> pattern_cube_point(1.0f0, theta, phi_low + phi_span * step))
        end
    end

    if style.show_rings
        equator = pattern_equator_angle(theta_limits)
        for (_, radius) in pattern_ring_levels(style, scale)
            radius > 0.0f0 || continue
            push_pattern_curve!(primitives, projection, style.ring_color, style.ring_width,
                step -> pattern_cube_point(radius, equator, phi_low + phi_span * step))
        end
    end

    if style.show_spokes
        equator = pattern_equator_angle(theta_limits)
        for phi in style.spoke_angles
            pattern_angle_within(phi, phi_limits) || continue
            # Straight out from the centre, so the four of them cross at the origin and read as the
            # axes of the plane the rings are in.
            push_pattern_curve!(primitives, projection, style.spoke_color, style.spoke_width,
                step -> pattern_cube_point(step, equator, phi))
        end
    end
    return primitives
end

"""
The polar angle the rings and spokes are drawn at — the equator, unless the view does not reach it,
in which case the edge of what is shown.

A hemisphere cut at θ = π/2 keeps its rings on the equator, where they belong. A narrower cone has
no equator to put them on, and rings hanging in the middle of nothing would be worse than rings at
the rim of what is drawn.
"""
pattern_equator_angle(theta_limits::Tuple{Float32,Float32})::Float32 =
    clamp(Float32(π) / 2.0f0, theta_limits[1], theta_limits[2])

"""
Whether an angle is one of the directions being shown, allowing for a full turn's worth of
wrapping — a spoke at 0 belongs to a view running from 0 to 2π and equally to one running from
-π to π.
"""
function pattern_angle_within(angle::Float32, limits::Tuple{Float32,Float32})::Bool
    low, high = limits
    high > low || return false
    turn = 2.0f0 * Float32(π)
    wrapped = low + mod(angle - low, turn)
    return wrapped <= high + 1.0f-4
end

"""
Chain a curve sampled at `PATTERN_CURVE_SEGMENTS` steps into depth-carrying segments. `point(step)`
takes a parameter in `[0, 1]` and answers a point in box coordinates.
"""
function push_pattern_curve!(primitives::Vector{PatternPrimitive}, projection::SurfaceProjection,
    color::Vec4{Float32}, width::Float32, point::Function)

    previous_cube = point(0.0f0)
    previous = surface_project_cube(projection, previous_cube)
    previous_depth = surface_depth_cube(projection, previous_cube)

    for step in 1:PATTERN_CURVE_SEGMENTS
        cube = point(Float32(step) / Float32(PATTERN_CURVE_SEGMENTS))
        projected = surface_project_cube(projection, cube)
        depth = surface_depth_cube(projection, cube)

        push!(primitives, pattern_segment((previous_depth + depth) / 2.0f0, previous, projected, width, color))

        previous, previous_depth = projected, depth
    end
    return primitives
end

"""
    pattern_ring_levels(style, scale) -> Vector{Tuple{Float32,Float32}}

The rings to draw, as (gain in dB, radius as a fraction of the shell).

On **round multiples of `ring_step`**, the way an axis is ticked — not stepped down from the outer
limit. That is what makes the plot readable in absolute units: an antenna peaking at 14.3 dBi gets
rings at 10, 0 and -10 dBi, numbers a reader can do arithmetic with, rather than at 14.3, 4.3 and
-5.7, which are not. A quantity normalized to a round peak is unchanged by this, since 0 is a
multiple of everything.

`r_min` itself gets no ring: a circle of radius zero is a dot. `r_max` gets one only if it happens
to land on a multiple, in which case it coincides with the shell.
"""
function pattern_ring_levels(style::PatternStyle,
    scale::Tuple{Float32,Float32})::Vector{Tuple{Float32,Float32}}

    r_min, r_max = scale
    span = r_max - r_min
    span > 0.0f0 || return Tuple{Float32,Float32}[]

    step = style.ring_step
    rings = Tuple{Float32,Float32}[]

    # From the highest multiple of the step at or below the outer limit, inward.
    level = floor(r_max / step) * step
    # A step far finer than the span would ask for thousands of rings; the guard is on the count
    # rather than on the step, because what is too fine depends on the span and not on the unit.
    while level > r_min + span * 1.0f-4 && length(rings) < PATTERN_MAX_RINGS
        push!(rings, (Float32(level), Float32((level - r_min) / span)))
        level -= step
    end
    return rings
end

"""
Most rings a plot will draw, whatever step it is asked for. A guard against a step so fine that the
rings become a filled disc and the frame takes a second to build.
"""
const PATTERN_MAX_RINGS = 32

"""
The gain each ring stands for, written just outside it.

Placed at the ring's rightmost point on screen — the silhouette from wherever the camera is — so
the numbers stay clear of the pattern instead of being written across it. Drawn after the mesh, so
a label is never hidden by the lobe it sits beside; this is the one part of the picture that does
not take part in the depth order, the same concession the surface plot makes for its tick labels.

**A label that would not fit is dropped**, working outward-in from the peak. Concentric rings crowd
together as the plot gets smaller, and four legends printed over each other say less than one:
what survives is the outer rings, which are the ones a reader is working from. The rings themselves
are all still drawn — only their names are rationed.
"""
function draw_pattern_ring_labels(view::PatternPlotView, projection::SurfaceProjection,
    projection_matrix::Mat4{Float32}, scale::Tuple{Float32,Float32})

    style = view.style
    (style.show_rings && style.show_ring_labels) || return

    font = get_default_font()
    gap = style.label_size_points / 2.0f0
    previous_left = Inf32

    for (level, radius) in pattern_ring_levels(style, scale)
        radius > 0.0f0 || continue

        anchor = Point2f(-Inf32, 0.0f0)
        for step in 0:(PATTERN_CURVE_SEGMENTS-1)
            phi = 2.0f0 * Float32(π) * Float32(step) / Float32(PATTERN_CURVE_SEGMENTS)
            projected = surface_project_cube(projection,
                pattern_cube_point(radius, Float32(π) / 2.0f0, phi))
            projected[1] > anchor[1] && (anchor = projected)
        end

        text = pattern_ring_label(level, style)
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
    pattern_vector_cube(point) -> (x, y, z)

A point of an arrow (`Vector3Element`) in a pattern's box: isotropic, as `pattern_cube_point` is,
with a length of 1 reaching the shell. A unit vector is therefore a direction drawn out to the shell,
whatever the pattern's value there — it is a question asked of the pattern, and has to be seen
whether the answer in that direction is a lobe or a null.
"""
pattern_vector_cube(point::Point3f)::NTuple{3,Float32} =
    (PATTERN_RADIUS * point[1], PATTERN_RADIUS * point[2], PATTERN_RADIUS * point[3])

"""
The name each arrow carries, written just past its tip. A pattern plot has no legend, so an arrow's
`label` is said where the arrow is.
"""
function draw_pattern_direction_labels(view::PatternPlotView, projection::SurfaceProjection,
    projection_matrix::Mat4{Float32})

    style = view.style
    font = get_default_font()
    centre = surface_project_cube(projection, (0.0f0, 0.0f0, 0.0f0))

    for element in view.elements
        element isa Vector3Element || continue
        isempty(element.label) && continue
        color = element.muted ? Vec4{Float32}(element.color[1], element.color[2], element.color[3],
            0.4f0 * element.color[4]) : element.color

        for index in eachindex(element.origins)
            tip = surface_project_cube(projection, pattern_vector_cube(vector3_tip(element, index)))
            away_x = tip[1] - centre[1]
            away_y = tip[2] - centre[2]
            norm = sqrt(away_x^2 + away_y^2)
            # Pointing straight at the viewer: no direction on screen to push the label along, and a
            # label on the tip would sit on the cone.
            norm > 1.0f-3 || continue

            offset = style.label_size_points
            draw_text_anchored(font, element.label,
                tip[1] + offset * away_x / norm, tip[2] + offset * away_y / norm,
                style.label_size_points, projection_matrix, color;
                anchor_x=:center, anchor_y=:middle)
        end
    end
    return
end

"""
The azimuth each spoke stands for, written at the end of it.

Placed a little beyond the shell along the spoke's own direction, so a label sits where its line
points and a reader can tell at a glance which way round the plot is. Drawn after the mesh for the
same reason the ring labels are — a name hidden behind a lobe names nothing.
"""
function draw_pattern_spoke_labels(view::PatternPlotView, projection::SurfaceProjection,
    projection_matrix::Mat4{Float32}, phi_limits::Tuple{Float32,Float32})

    style = view.style
    (style.show_spokes && style.show_spoke_labels) || return

    theta_limits, _ = pattern_display_angles(view.state, view.elements)
    equator = pattern_equator_angle(theta_limits)
    centre = surface_project_cube(projection, (0.0f0, 0.0f0, 0.0f0))
    font = get_default_font()

    for phi in style.spoke_angles
        pattern_angle_within(phi, phi_limits) || continue

        tip = surface_project_cube(projection, pattern_cube_point(1.0f0, equator, phi))
        away_x = tip[1] - centre[1]
        away_y = tip[2] - centre[2]
        norm = sqrt(away_x^2 + away_y^2)
        # A spoke pointing straight at the viewer projects onto nothing: there is no direction to
        # push its label away along, and a label on the centre would sit on the pattern.
        norm > 1.0f-3 || continue

        offset = style.label_size_points
        draw_text_anchored(font, pattern_angle_label(phi, style),
            tip[1] + offset * away_x / norm, tip[2] + offset * away_y / norm,
            style.label_size_points, projection_matrix, style.label_color;
            anchor_x=:center, anchor_y=:middle)
    end
    return
end

"""
What a spoke is called: its azimuth, in degrees or in multiples of π, spelled as `PolarPlot` spells
its angular labels so the two plots do not disagree about what an angle looks like.
"""
function pattern_angle_label(angle::Float32, style::PatternStyle)::String
    turn = 2.0f0 * Float32(π)
    wrapped = mod(angle, turn)

    if style.angle_label_format === :degrees
        return string(round(Int, rad2deg(wrapped)), "°")
    end

    multiple = wrapped / Float32(π)
    abs(multiple) < 0.01f0 && return "0"
    return string(round(multiple, digits=2), "π")
end

"""
What a ring is called: its own value, and the unit `PatternStyle.label` names.

Through the shared tick formatter rather than rounded to an integer here — the unit is the
caller's, and a scale in volts per metre has rings at 0.25 and 0.5 as readily as one in decibels
has them at -10 and -20.
"""
function pattern_ring_label(level::Float32, style::PatternStyle)::String
    text = tick_label(NUMERIC_TICKS, Float64(level), style.tick_significant_digits;
        step=Float64(style.ring_step))
    return isempty(style.label) ? text : string(text, " ", style.label)
end

# ── Turning it with the mouse ─────────────────────────────────────────────────

"""
Left-press and drag turns the pattern; Ctrl/Cmd or Shift with the wheel zooms its dB scale.

The turn is `SurfacePlot`'s entire — same camera, same anchored (not accumulated) drag, same
directions — because a reader who has turned one 3D plot in this application has learned how to
turn the other. Only the camera inside the state is replaced; the scale rides along untouched.

The wheel follows `PolarPlot` just as exactly, and deliberately: **Ctrl/Cmd** moves the outer limit
and **Shift** the inner one, on the plot whose radius is also a scale rather than a distance. Plain
scroll is left for whatever the plot is sitting in.
"""
function detect_click(
    view::PatternPlotView,
    mouse_state::InputState,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32,
    parent_z::Int32
)::Union{ClickResult,Nothing}

    z = Int32(parent_z + 1)

    over_plot = hit_test(x, y, width, height, Float32(mouse_state.x), Float32(mouse_state.y))

    # A pinch moves the ceiling: spreading the fingers brings it in, so the pattern grows.
    if is_pinching(mouse_state) && over_plot
        step = pinch_zoom_factor(mouse_state) - 1.0f0
        return ClickResult(z, () -> view.on_state_change(pattern_zoom(view.state, view.elements, step, true, false)))
    end

    if mouse_state.scroll_y != 0.0f0
        adjust_ceiling = is_command_key(mouse_state.modifier_keys)
        adjust_floor = mouse_state.modifier_keys.shift

        if (adjust_ceiling || adjust_floor) && over_plot
            step = 1.0f0 - scroll_zoom_factor(mouse_state)
            zoom_action() = view.on_state_change(
                pattern_zoom(view.state, view.elements, step, adjust_ceiling, adjust_floor))
            return ClickResult(z, zoom_action)
        end
    end

    if !mouse_state.is_dragging[LeftButton]
        view.state.camera.drag_anchor === nothing ||
            view.on_state_change(PatternState(view.state; camera=end_surface_drag(view.state.camera)))
        return nothing
    end

    drag_start = mouse_state.drag_start_position[LeftButton]
    drag_start === nothing && return nothing
    start_x = Float32(drag_start[1]) - x
    start_y = Float32(drag_start[2]) - y
    (0.0f0 <= start_x <= width && 0.0f0 <= start_y <= height) || return nothing

    rotate_action() = handle_pattern_rotate_drag(view, mouse_state, width, height)
    return ClickResult(z, rotate_action)
end

"""
Apply one frame of a rotate drag. See `handle_surface_rotate_drag`, whose arithmetic this is.
"""
function handle_pattern_rotate_drag(view::PatternPlotView, mouse_state::InputState,
    width::Float32, height::Float32)

    cursor_x = Float32(mouse_state.x)
    cursor_y = Float32(mouse_state.y)
    camera = view.state.camera

    anchored = begin_surface_drag(camera, cursor_x, cursor_y)
    turned = surface_drag_rotation(anchored, cursor_x, cursor_y, width, height)

    unchanged = turned.azimuth == camera.azimuth &&
                turned.elevation == camera.elevation &&
                camera.drag_anchor !== nothing
    unchanged && return nothing

    view.on_state_change(PatternState(view.state; camera=turned))
    return nothing
end
