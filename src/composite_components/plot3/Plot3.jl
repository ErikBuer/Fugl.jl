include("surface_projection.jl")
include("frame3.jl")
# The axes' types first: the state holds the axes and the style their look.
include("axes/axes_types.jl")
include("plot3_style.jl")
include("plot3_state.jl")
include("surface_navigation.jl")
include("coordinates.jl")
# What elements draw into (`plot3_primitive.jl`), the shared 3D element interface, then the element
# types that implement it — see `plot3_element.jl`.
include("plot3_primitive.jl")
include("plot3_element.jl")
include("plot3_geometry.jl")
include("plot3_decimate.jl")
include("plot3_gpu_draw.jl")
include("surface_element.jl")
include("scatter3_element.jl")
include("vector3_element.jl")
include("line3_element.jl")
include("mesh3_element.jl")
include("globe_tiles.jl")
include("globe_element.jl")
include("globe_texture_draw.jl")
include("pattern_element.jl")
include("pattern_geometry.jl")
# What each kind of axes does with the interface `axes/axes.jl` names.
include("axes/axes.jl")
include("axes/box_axes.jl")
include("axes/radial_axes.jl")
include("axes/spherical_axes.jl")
include("axes/cylindrical_axes.jl")

struct Plot3View <: AbstractView
    elements::Vector{AbstractPlotElement}
    state::Plot3State
    style::Plot3Style
    on_state_change::StateCallback{Plot3State}
end

"""
    Plot3(elements, style=Plot3Style(), state=Plot3State(), on_state_change)

A 3D plot: any `AbstractPlot3Element`s — surfaces, point clouds, lines, arrows, meshes, globes,
radiation patterns — drawn in one depth-sorted pass, inside the axes `state.axes` names.

The axes make the kind of plot. `BoxAxes` (the default) is three ticked axes around a box — a height
field, a cloud, a scene. `SphericalAxes` is a shell with rings and spokes whose radius is a scale —
a radiation pattern; `SphericalPlot` is this with those axes. `CylindricalAxes` is a polar plot
extruded along z; `CylindricalPlot` is this with those axes.

The camera moves as a CAD program's does (`surface_navigation`): left drag orbits about the point
under the press, middle drag pans, the wheel and a pinch zoom about the cursor, a double-click fits.
Axes with a radial scale take **Ctrl/Cmd + scroll** for the outer limit and **Ctrl/Cmd + Shift +
scroll** for the inner one first (`radial_scale_gesture`), as `PolarPlot` does; a double-click
hands their scale back to auto-scaling as well. `on_state_change` is handed the new state; the
caller owns it, as every other plot here does.

# Example
```julia
x = range(-3, 3, length=60)
y = range(-3, 3, length=60)
z = [exp(-(xi^2 + yi^2) / 2) for xi in x, yi in y]

Plot3([SurfaceElement(z; x_range=(-3, 3), y_range=(-3, 3))],
    Plot3Style(; axes_style=BoxAxesStyle(; x_label="x", y_label="y", z_label="amplitude")),
    Plot3State(; azimuth=-1.0f0, elevation=0.5f0))
```
"""
function Plot3(
    elements::Vector{<:AbstractPlotElement},
    style::Plot3Style=Plot3Style(),
    state::Plot3State=Plot3State(),
    on_state_change::F=(new_state) -> nothing
)::Plot3View where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return Plot3View(Vector{AbstractPlotElement}(elements), state, style,
        wrap_callback(StateCallback{Plot3State}, on_state_change))
end

measure(view::Plot3View)::Tuple{Float32,Float32} = (Inf32, Inf32)

apply_layout(view::Plot3View, x::Float32, y::Float32, width::Float32, height::Float32) =
    (x, y, width, height)

function interpret_view(
    view::Plot3View,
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
        render_plot3_content(view, x_points, y_points, width_points, height_points, projection_matrix)
        return
    end

    scale_factor = render_scale()
    cache_width_pixels, cache_height_pixels = render_cache_pixel_size(width_points, height_points, scale_factor)
    (cache_width_pixels > 0 && cache_height_pixels > 0) || return

    cache = get_render_cache(view.state.cache_id)
    # With what has arrived in the background since (a globe's tiles), which changes the picture
    # without changing anything handed in.
    content_hash = hash((plot_elements_identity_hash(view.elements), view.state, view.style, PLOT_ASYNC_GENERATION[]))
    bounds_pixels = (x_points * scale_factor, y_points * scale_factor,
        Float32(cache_width_pixels), Float32(cache_height_pixels))

    if should_invalidate_cache(cache, content_hash, bounds_pixels) || !cache.is_valid
        # With a depth buffer, which the GPU path draws against (`plot3_gpu_draw.jl`).
        if cache.framebuffer === nothing || cache.depth_texture === nothing ||
           cache.cache_width != cache_width_pixels || cache.cache_height != cache_height_pixels
            (framebuffer, color_texture, depth_texture) = create_render_framebuffer(cache_width_pixels, cache_height_pixels; with_depth=true)
            update_cache!(cache, framebuffer, color_texture, depth_texture, content_hash, bounds_pixels)
        else
            update_cache!(cache, content_hash, bounds_pixels)
        end

        render_plot3_to_framebuffer(view, cache, width_points, height_points, projection_matrix)
    end

    if cache.is_valid && cache.color_texture !== nothing
        draw_cached_texture(current_backend(), cache.color_texture, x_points, y_points, width_points, height_points, projection_matrix)
    end
end

function render_plot3_to_framebuffer(
    view::Plot3View,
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
        render_plot3_content(view, 0.0f0, 0.0f0, width_points, height_points, framebuffer_projection;
            gpu=cache.depth_texture !== nothing)
    finally
        pop_viewport!()
        pop_framebuffer!()
    end
end

"""
    render_plot3_content(view, x, y, width, height, projection_matrix; gpu=false)

The plot drawn at its place, with its axes deciding everything particular to them (`axes/axes.jl`):

1. the axes are resolved against the data (an auto-scaled radial scale takes the data's extent), and
   the elements are drawn with the state holding the resolved axes — so an element whose geometry
   depends on the scale (a pattern's shell, a point in `coords=:spherical`) sees concrete limits;
2. the axes lay out the frame and fit the box at the camera's angle; the plot remembers that fit
   for the gestures of the next frames;
3. what the axes draw behind everything (a box's panes);
4. the elements and the axes' depth-sorted decoration (a shell, rings, spokes) in one pass — on the
   GPU depth-buffered (`draw_plot3_gpu`), otherwise one stable sort into one mesh;
5. the axes' labels on top.
"""
function render_plot3_content(
    view::Plot3View,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32,
    projection_matrix::Mat4{Float32};
    gpu::Bool=false
)
    axes = resolve_plot3_axes(view.state.axes, view.elements)
    # The rest compiled once per kind of axes, so that what takes the axes and their look together
    # is a static call: three kinds of each are nine pairs, more than a call is split into.
    render_plot3_content(view, axes, x, y, width, height, projection_matrix, gpu)
end

function render_plot3_content(view::Plot3View, axes::A, x::Float32, y::Float32, width::Float32,
    height::Float32, projection_matrix::Mat4{Float32}, gpu::Bool) where {A<:AbstractAxes3}
    style = view.style
    elements = view.elements
    state = Plot3State(view.state; axes=axes)
    axes_style = plot3_axes_style(style.axes_style, axes)

    layout = plot3_axes_layout(axes, axes_style, style, elements, x, y, width, height)
    layout === nothing && return

    projection = surface_targeted(plot3_axes_fit(layout, state.azimuth, state.elevation, state.zoom),
        state.target)
    remember_surface_projection!(state.cache_id, projection, x, y,
        (azimuth, elevation, zoom) -> plot3_axes_fit(layout, azimuth, elevation, zoom))

    draw_plot3_axes_backdrop(layout, axes_style, style, projection, projection_matrix)

    primitives = take_scratch!(PLOT3_PRIMITIVE_SCRATCH)
    if gpu
        # The elements' screen primitives, then the axes' decoration (a shell, rings), sorted together.
        geometries, layers = collect_surface_gpu_parts!(primitives, elements, projection, state, style)
        collect_plot3_axes_primitives!(primitives, layout, axes_style, style, projection)
        sort_plot3_primitives!(primitives)
        draw_plot3_gpu(geometries, primitives, projection, surface_light_direction(projection),
            style.shading, x, y, width, height, projection_matrix; layers=layers)
    else
        # A vector export: one mesh, far facets first — split around a layer where there is one,
        # which on SVG and PDF there is not: a globe is facets there.
        collect_plot3_axes_primitives!(primitives, layout, axes_style, style, projection)
        for draw in build_surface_draws(elements, projection, state, style; extra=primitives)
            draw isa TriangleMesh ? draw_triangle_mesh(current_backend(), draw, projection_matrix) :
            draw_plot3_layer(current_backend(), draw, projection_matrix)
        end
    end
    give_back_scratch!(PLOT3_PRIMITIVE_SCRATCH, primitives)

    draw_plot3_axes_labels(layout, axes_style, style, elements, projection, projection_matrix)
    return
end


"""
Where the light comes from, in box coordinates: over the viewer's shoulder, up and to the right.

Fixed to the *camera* rather than to the box, so turning the surface does not walk its facets
through a light they were not lit by — the relief reads the same at every angle, which is what a
reader comparing two views of the same data needs.
"""
function surface_light_direction(projection::SurfaceProjection)::NTuple{3,Float32}
    direction = ntuple(index -> projection.view[index] + 0.45f0 * projection.up[index] +
                                0.25f0 * projection.right[index], 3)
    norm = sqrt(direction[1]^2 + direction[2]^2 + direction[3]^2)
    norm > 0.0f0 || return projection.view
    return ntuple(index -> direction[index] / norm, 3)
end

"""
Everything every 3D element draws, projected, coloured, and sorted far to near into one mesh.

Sorted across *all* the elements at once rather than one element at a time, and that is the whole
reason this function exists rather than each element drawing itself: two surfaces drawn one after
the other would have the second's far side over the first's near side, and a scatter drawn after a
surface would float in front of relief it is behind. One list, one sort, one mesh, one draw call.

A muted element is skipped here rather than inside each element's own collection, so that "muted"
cannot come to mean different things in different element types.
"""
function build_surface_mesh(elements::Vector{<:AbstractPlotElement}, projection::SurfaceProjection,
    state::Plot3State, style::Plot3Style)::TriangleMesh

    primitives = Plot3Primitive[]
    light = surface_light_direction(projection)
    cap = surface_export_cap(elements, state, style)

    for element in elements
        element isa AbstractPlot3Element || continue
        plot_element_muted(element) && continue
        as_plot3_element(element) do element
            collect_plot3_element!(primitives, element, projection, state, style, light; cap=cap)
        end
    end

    # **Stable**, and that is load-bearing. A surface contributes each facet's fill and then its
    # mesh lines at exactly the same depth, relying on the lines being emitted after the fill they
    # belong to. An unstable sort (`QuickSort`) here would scatter some
    # facets' edges behind their own fills — an intermittent, camera-angle-dependent flicker of
    # missing mesh lines, which is a miserable thing to track down later.
    sort_plot3_primitives!(primitives)

    mesh = TriangleMesh()
    for primitive in primitives
        emit_plot3_primitive!(mesh, primitive)
    end
    return mesh
end

"""
    collect_surface_gpu_parts!(primitives, elements, projection, state, style) -> (geometries, layers)

What the GPU pass draws: the geometry of every element that has it, keyed for the GPU's buffers,
and the layers (a textured globe, which writes its own depth); the projected primitives of every
element without geometry are appended to `primitives`, unsorted — the caller adds the axes' and
sorts them all once (`sort_plot3_primitives!`).
"""
function collect_surface_gpu_parts!(primitives::Vector{Plot3Primitive}, elements::Vector{<:AbstractPlotElement},
    projection::SurfaceProjection, state::Plot3State, style::Plot3Style)
    geometries = Tuple{UInt,Plot3Geometry}[]
    layers = AbstractPlot3Layer[]
    light = surface_light_direction(projection)
    for element in elements
        element isa AbstractPlot3Element || continue
        plot_element_muted(element) && continue
        as_plot3_element(element) do element
            count = length(layers)
            collect_plot3_layers!(layers, element, projection, state, style, light)
            length(layers) > count && return
            geometry = cached_plot3_geometry(element, state, style)
            if geometry === nothing
                collect_plot3_primitives!(primitives, element, projection, state, style, light)
            else
                push!(geometries, (plot3_geometry_key(element, state, style), geometry))
            end
            return
        end
    end
    return (geometries, layers)
end

"""
The most triangles an element keeps: limited only in a vector export over
`PLOT3_VECTOR_TRIANGLE_BUDGET`.
"""
surface_export_cap(elements::Vector{<:AbstractPlotElement}, state::Plot3State, style::Plot3Style)::Int =
    vector_output(current_backend()) ? plot3_vector_cap(elements, state, style) : typemax(Int)

"""
    build_surface_draws(elements, projection, state, style) -> Vector{Union{TriangleMesh,AbstractPlot3Layer}}

What `build_surface_mesh` builds — with `extra`, primitives the plot's axes add (a shell, rings),
sorted in — cut where the elements' layers sort into it: the mesh of everything
behind the first layer, the layer, the mesh of what lies between it and the next, and so on. With no
layers it is the one mesh.
"""
function build_surface_draws(elements::Vector{<:AbstractPlotElement}, projection::SurfaceProjection,
    state::Plot3State, style::Plot3Style;
    extra::Vector{Plot3Primitive}=Plot3Primitive[])::Vector{Union{TriangleMesh,AbstractPlot3Layer}}

    primitives = copy(extra)
    layers = AbstractPlot3Layer[]
    light = surface_light_direction(projection)
    cap = surface_export_cap(elements, state, style)
    for element in elements
        element isa AbstractPlot3Element || continue
        plot_element_muted(element) && continue
        as_plot3_element(element) do element
            collect_plot3_element!(primitives, element, projection, state, style, light; cap=cap)
            collect_plot3_layers!(layers, element, projection, state, style, light)
        end
    end
    # Stable, for the reason `build_surface_mesh` gives.
    sort_plot3_primitives!(primitives)
    sort!(layers; by=plot3_layer_depth, alg=MergeSort)

    draws = Union{TriangleMesh,AbstractPlot3Layer}[]
    mesh = TriangleMesh()
    next = 1
    for layer in layers
        depth = plot3_layer_depth(layer)
        while next <= length(primitives) && primitives[next].depth < depth
            emit_plot3_primitive!(mesh, primitives[next])
            next += 1
        end
        push!(draws, mesh)
        push!(draws, layer)
        mesh = TriangleMesh()
    end
    for index in next:length(primitives)
        emit_plot3_primitive!(mesh, primitives[index])
    end
    push!(draws, mesh)
    return draws
end

has_plot3_geometry(::SurfaceElement)::Bool = true

plot3_content_hash(element::SurfaceElement)::UInt =
    hash((plot3_bits_hash(element.z), element.x_range, element.y_range, element.value_range,
        element.colormap, element.show_mesh))

"""
The facets of one surface: each cell two triangles, split along its 1–3 diagonal, coloured by the
cell's mean height, never culled (a height field has no inside); its outline after it when the plot
and the surface both show the mesh.

A cell with a non-finite corner is dropped rather than drawn at some invented height: a gap in a
surface is a gap, and filling it in is inventing data.

The outline belongs to the second triangle (`push_plot3_edge!`), so on the CPU it is drawn straight
after the cell at that triangle's depth, and on the GPU against the cell's own plane — never over a
facet in front of it.
"""
function plot3_geometry(element::SurfaceElement, state::Plot3State, style::Plot3Style)::Plot3Geometry
    geometry = Plot3Geometry()
    x_count, y_count = size(element.z)
    (x_count >= 2 && y_count >= 2) || return geometry

    x_indices = surface_sample_indices(x_count, state.max_cells)
    y_indices = surface_sample_indices(y_count, state.max_cells)
    x_positions = [surface_sample_position(element.x_range, index, x_count) for index in x_indices]
    y_positions = [surface_sample_position(element.y_range, index, y_count) for index in y_indices]

    value_low, value_high = element.value_range
    value_span = value_high - value_low
    value_span > 0.0f0 || (value_span = 1.0f0)
    show_mesh = state.show_mesh && element.show_mesh

    for x_cell in 1:(length(x_indices)-1), y_cell in 1:(length(y_indices)-1)
        x_index_low, x_index_high = x_indices[x_cell], x_indices[x_cell+1]
        y_index_low, y_index_high = y_indices[y_cell], y_indices[y_cell+1]
        heights = (element.z[x_index_low, y_index_low], element.z[x_index_high, y_index_low],
            element.z[x_index_high, y_index_high], element.z[x_index_low, y_index_high])
        all(isfinite, heights) || continue

        x_low, x_high = x_positions[x_cell], x_positions[x_cell+1]
        y_low, y_high = y_positions[y_cell], y_positions[y_cell+1]
        corners = (Point3f(x_low, y_low, heights[1]), Point3f(x_high, y_low, heights[2]),
            Point3f(x_high, y_high, heights[3]), Point3f(x_low, y_high, heights[4]))

        mean_height = (heights[1] + heights[2] + heights[3] + heights[4]) / 4.0f0
        red, green, blue = colormap_color(element.colormap, clamp((mean_height - value_low) / value_span, 0.0f0, 1.0f0))
        color = Vec4{Float32}(red, green, blue, 1.0f0)

        push_plot3_triangle!(geometry, corners[1], corners[2], corners[3], color, false)
        push_plot3_triangle!(geometry, corners[3], corners[4], corners[1], color, false)
        if show_mesh
            for index in 1:4
                push_plot3_edge!(geometry, corners[index], corners[mod1(index + 1, 4)],
                    style.mesh_color, style.mesh_width)
            end
        end
    end
    return geometry
end

"""
How brightly one facet is lit: Lambert against `light`, mixed with flat colour by `shading`.

The dot product is taken in absolute value, so a facet's brightness does not depend on which way
its normal happens to have come out — a height field has no inside, and a fold lit from behind is a
fold, not a hole.
"""
function surface_facet_shade(corners::NTuple{4,NTuple{3,Float32}}, light::NTuple{3,Float32},
    shading::Float32)::Float32
    # Corners 2 and 4 against 1: the cross product of the facet's two edges from its first corner.
    return plot3_facet_shade(plot3_triangle_normal(corners[1], corners[2], corners[4]), light, shading)
end

"""
How brightly a facet with this (unnormalized) normal is lit — `surface_facet_shade`'s rule, for
anything that already has its normal, such as a mesh's triangle.
"""
function plot3_facet_shade(normal::NTuple{3,Float32}, light::NTuple{3,Float32}, shading::Float32)::Float32
    shading > 0.0f0 || return 1.0f0
    norm = sqrt(normal[1]^2 + normal[2]^2 + normal[3]^2)
    norm > 0.0f0 || return 1.0f0

    lambert = abs((normal[1] * light[1] + normal[2] * light[2] + normal[3] * light[3]) / norm)
    return (1.0f0 - shading) + shading * clamp(lambert, 0.0f0, 1.0f0)
end

# ── Turning it with the mouse ─────────────────────────────────────────────────

"""
How far a drag across the full width (or height) of the plot turns it: half a turn.

The same rate mplot3d uses, and it is the rate that makes the gesture feel like a hand on the
object rather than a scrollbar: the far corner of the box follows the cursor at roughly the speed
the cursor moves.
"""
const SURFACE_DRAG_TURN = Float32(π)

"""
    begin_surface_drag(state, cursor_x, cursor_y) -> Plot3State

Remember where a turn started, unless one is already in progress. See `SurfaceDragAnchor`.
"""
begin_surface_drag(state::Plot3State, cursor_x::Float32, cursor_y::Float32)::Plot3State =
    state.drag_anchor === nothing ?
    Plot3State(state; drag_anchor=SurfaceDragAnchor(cursor_x, cursor_y, state.azimuth, state.elevation)) :
    state

"""
    end_surface_drag(state) -> Plot3State

Forget where the turn started — what a release leaves behind. The camera stays where the drag put
it; only the anchor goes, so the next press starts a new turn from here.
"""
end_surface_drag(state::Plot3State)::Plot3State =
    state.drag_anchor === nothing ? state : Plot3State(state; drag_anchor=nothing)

"""
    surface_drag_rotation(state, cursor_x, cursor_y, width, height) -> Plot3State

Where the camera goes with the cursor at `(cursor_x, cursor_y)`, given the turn `state` is anchored
at (`begin_surface_drag`).

**Absolute, not incremental.** The angle is a function of the total travel since the press and the
camera at the press, so replaying the same cursor position gives the same camera however many
frames it takes, and a hand held still cannot walk the picture. An anchorless state is turned from
where it is, which is what the first frame of a drag does.

The directions are "grab the object", the convention every 3D plot is turned by, and they are the
part of this that can be wrong in a way no test of the event plumbing would catch:

- Dragging **right** carries the near corner right, which means walking the camera the other way,
  so the azimuth *decreases*.
- Dragging **down** tips the top of the box toward the viewer — more of the top is seen — so the
  elevation *increases*. (Screen y grows downward.)

Elevation is clamped short of the poles, where the azimuth would stop meaning anything (see
`SURFACE_MAX_ELEVATION`).
"""
function surface_drag_rotation(state::Plot3State, cursor_x::Float32, cursor_y::Float32,
    width::Float32, height::Float32)::Plot3State

    width > 0.0f0 && height > 0.0f0 || return state

    anchor = state.drag_anchor
    anchor === nothing && return state

    delta_x = cursor_x - anchor.cursor_x
    delta_y = cursor_y - anchor.cursor_y

    azimuth = anchor.azimuth - SURFACE_DRAG_TURN * delta_x / width
    elevation = clamp(anchor.elevation + SURFACE_DRAG_TURN * delta_y / height,
        -SURFACE_MAX_ELEVATION, SURFACE_MAX_ELEVATION)

    # Kept in (-π, π] rather than allowed to wind: the angle is written into saved files and shown
    # in a settings field, and "-740°" is the same view as "-20°" spelled unreadably. Safe to do on
    # every frame precisely because this is computed from the anchor — wrapping an accumulating
    # angle would put a discontinuity into the gesture.
    azimuth = Float32(rem2pi(Float64(azimuth), RoundNearest))

    return Plot3State(state; azimuth=azimuth, elevation=elevation)
end

"""
The camera moves as in a CAD program (`surface_navigation`): left drag or Shift + middle drag
orbits — about the point under the press, when something is drawn there — middle drag pans, the
wheel, a pinch and Ctrl/Cmd + scroll zoom about the cursor; on a trackpad two fingers pan and
Shift + two fingers orbit. A double-click fits the view again.

Axes with a radial scale come first: Ctrl/Cmd + scroll moves their outer limit and Ctrl/Cmd +
Shift + scroll their inner one (`plot3_axes_gesture`, `radial_scale_gesture` — `PolarPlot`'s
gestures), so there the camera zooms with the wheel and a pinch. A double-click also hands their
scale back to auto-scaling.

A drag has to *start* inside the plot to count, which is what keeps a drag that began on a
neighbouring control from turning the surface as it passes over — and, once it has started, the
cursor may leave the plot without letting go of it.
"""
function detect_click(
    view::Plot3View,
    mouse_state::InputState,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32,
    parent_z::Int32
)::Union{ClickResult,Nothing}

    z = Int32(parent_z + 1)
    state = view.state
    over_plot = hit_test(x, y, width, height, Float32(mouse_state.x), Float32(mouse_state.y))

    if over_plot
        axes = plot3_axes_gesture(state.axes, view.elements, mouse_state)
        if axes !== nothing
            return ClickResult(z, () -> view.on_state_change(Plot3State(state; axes=axes)))
        end
        if mouse_state.was_double_clicked[LeftButton]
            reset = Plot3State(fit_surface_view(state); axes=reset_plot3_axes(state.axes))
            reset == state && return nothing
            return ClickResult(z, () -> view.on_state_change(reset))
        end
    end

    released = surface_navigation_released(state, mouse_state)
    # Released: drop the anchor, so the next press starts from where this one left off.
    released === nothing || view.on_state_change(released)

    moved = surface_navigation(something(released, state), mouse_state, x, y, width, height)
    moved === nothing && return nothing
    return ClickResult(z, () -> view.on_state_change(moved))
end
