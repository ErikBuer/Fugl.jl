include("surface_projection.jl")
include("surface_style.jl")
include("surface_state.jl")
include("frame3.jl")
# The shared 3D element interface, then the element types that implement it. A surface is one of
# them rather than the thing this plot is for — see `plot3_element.jl`.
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

struct SurfacePlotView <: AbstractView
    elements::Vector{AbstractPlotElement}
    state::SurfaceState
    style::SurfaceStyle
    on_state_change::StateCallback{SurfaceState}
end

"""
    SurfacePlot(elements, style, state, on_state_change)

A 3D surface plot.

Left-press and drag turns it — `on_state_change` is handed the new camera, and the caller owns the
state, as every other plot here does with its own (see `surface_drag_rotation` for the directions,
and `test/surface_plot_demo.jl` for the whole of what a caller has to write).

# Example
```julia
x = range(-3, 3, length=60)
y = range(-3, 3, length=60)
z = [exp(-(xi^2 + yi^2) / 2) for yi in y, xi in x]

SurfacePlot([SurfaceElement(z; x_range=(-3, 3), y_range=(-3, 3))],
    SurfaceStyle(; x_label="x", y_label="y", z_label="amplitude"),
    SurfaceState(; azimuth=-1.0f0, elevation=0.5f0))
```
"""
function SurfacePlot(
    elements::Vector{<:AbstractPlotElement},
    style::SurfaceStyle=SurfaceStyle(),
    state::SurfaceState=SurfaceState(),
    on_state_change=(new_state) -> nothing
)::SurfacePlotView
    return SurfacePlotView(Vector{AbstractPlotElement}(elements), state, style,
        wrap_callback(StateCallback{SurfaceState}, on_state_change))
end

measure(view::SurfacePlotView)::Tuple{Float32,Float32} = (Inf32, Inf32)

apply_layout(view::SurfacePlotView, x::Float32, y::Float32, width::Float32, height::Float32) =
    (x, y, width, height)

function interpret_view(
    view::SurfacePlotView,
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
        render_surface_content(view, x_points, y_points, width_points, height_points, projection_matrix)
        return
    end

    scale_factor = render_scale()
    cache_width_pixels, cache_height_pixels = render_cache_pixel_size(width_points, height_points, scale_factor)
    (cache_width_pixels > 0 && cache_height_pixels > 0) || return

    cache = get_render_cache(view.state.cache_id)
    # With what has arrived in the background since (a globe's tiles), which changes the picture
    # without changing anything handed in.
    content_hash = hash((view.elements, view.state, view.style, PLOT_ASYNC_GENERATION[]))
    bounds_pixels = (x_points * scale_factor, y_points * scale_factor,
        Float32(cache_width_pixels), Float32(cache_height_pixels))

    if should_invalidate_cache(cache, content_hash, bounds_pixels) || !cache.is_valid
        # With a depth buffer, which the GPU path draws against (`plot3_gpu_draw.jl`).
        if cache.framebuffer === nothing || cache.depth_texture === nothing ||
           cache.cache_width != cache_width_pixels || cache.cache_height != cache_height_pixels
            (framebuffer, color_texture, depth_texture) = create_render_framebuffer(cache_width_pixels, cache_height_pixels; with_depth=true)
            update_cache!(cache, framebuffer, color_texture, depth_texture, content_hash, bounds_pixels)
        else
            update_cache!(cache, cache.framebuffer, cache.color_texture, cache.depth_texture, content_hash, bounds_pixels)
        end

        render_surface_plot_to_framebuffer(view, cache, width_points, height_points, projection_matrix)
    end

    if cache.is_valid && cache.color_texture !== nothing
        draw_cached_texture(current_backend(), cache.color_texture, x_points, y_points, width_points, height_points, projection_matrix)
    end
end

function render_surface_plot_to_framebuffer(
    view::SurfacePlotView,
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
        render_surface_content(view, 0.0f0, 0.0f0, width_points, height_points, framebuffer_projection;
            gpu=cache.depth_texture !== nothing)
    finally
        pop_viewport!()
        pop_framebuffer!()
    end
end

"""
How far an axis's *name* sits beyond its tick labels, as a multiple of the label size.
"""
const SURFACE_AXIS_NAME_GAP_FACTOR = 1.6f0

"""
    surface_label_margin(style, ticks) -> (horizontal, vertical)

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
function surface_label_margin(style::SurfaceStyle,
    ticks::NTuple{3,Vector{Float32}})::NamedTuple{(:horizontal, :vertical),Tuple{Float32,Float32}}
    style.show_tick_labels || return (horizontal=0.0f0, vertical=0.0f0)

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
        format = surface_tick_formats(style)[axis]
        for tick in ticks[axis]
            widest_tick = max(widest_tick,
                half_width(tick_label(format, Float64(tick), style.tick_significant_digits; step=step)))
        end
    end

    widest_name = 0.0f0
    has_name = false
    for name in (style.x_label, style.y_label, style.z_label)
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
surface_tick_formats(style::SurfaceStyle)::NTuple{3,AbstractTickFormat} =
    (style.x_tick_format, style.y_tick_format, style.z_tick_format)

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

function render_surface_content(
    view::SurfacePlotView,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32,
    projection_matrix::Mat4{Float32};
    gpu::Bool=false
)
    style = view.style
    state = view.state

    # The ticks first: what is written outside the box is what decides how much room the box has
    # (`surface_label_margin`), and they follow from the data ranges alone rather than from the
    # projection, so there is no circularity to break.
    x_range, y_range, z_range = surface_axis_ranges(view.elements)
    z_aspect = state.z_aspect
    if state.equal_axes
        x_range, y_range, z_range = surface_equal_axis_ranges(x_range, y_range, z_range)
        z_aspect = SURFACE_BOX_SPAN
    end

    ticks = (
        generate_tick_positions(x_range[1], x_range[2], SURFACE_TICK_COUNT; format=style.x_tick_format),
        generate_tick_positions(y_range[1], y_range[2], SURFACE_TICK_COUNT; format=style.y_tick_format),
        generate_tick_positions(z_range[1], z_range[2], SURFACE_TICK_COUNT; format=style.z_tick_format)
    )

    margin = surface_label_margin(style, ticks)
    inset_x = margin.horizontal
    inset_y = margin.vertical
    area = Rectangle(x + inset_x, y + inset_y, width - 2.0f0 * inset_x, height - 2.0f0 * inset_y)
    (area.width > 0.0f0 && area.height > 0.0f0) || return

    projection = fit_surface_projection(area;
        azimuth=state.azimuth, elevation=state.elevation, zoom=state.zoom,
        z_aspect=z_aspect, x_range=x_range, y_range=y_range, z_range=z_range)

    # Back walls first: they are the thing the surface is seen against, and the only faces of the
    # box a viewer outside it can see the inside of.
    draw_surface_panes(projection, style, ticks, projection_matrix)

    # Then the elements. On the GPU: a depth-buffered draw of geometry kept between frames, of the
    # layers (a textured globe), and of what the rest project.
    if gpu
        geometries, layers, primitives = surface_gpu_parts(view.elements, projection, state, style)
        draw_plot3_gpu(geometries, primitives, projection, surface_light_direction(projection),
            style.shading, x, y, width, height, projection_matrix; layers=layers)
        draw_surface_tick_labels(projection, style, ticks, projection_matrix)
        return
    end

    # Otherwise (a vector export) one mesh, far facets first — split around a layer where there is
    # one, which on SVG and PDF there is not: a globe is facets there.
    for draw in build_surface_draws(view.elements, projection, state, style)
        draw isa TriangleMesh ? draw_triangle_mesh(current_backend(), draw, projection_matrix) :
        draw_plot3_layer(current_backend(), draw, projection_matrix)
    end

    draw_surface_tick_labels(projection, style, ticks, projection_matrix)
    return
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
function draw_surface_panes(projection::SurfaceProjection, style::SurfaceStyle,
    ticks::NTuple{3,Vector{Float32}}, projection_matrix::Mat4{Float32})

    (style.show_panes || style.show_grid || style.show_box) || return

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

        style.show_panes && draw_rectangle(current_backend(), corners, style.pane_color, projection_matrix)

        if style.show_grid
            for (tick_axis, other_axis, other_extent) in ((axis_a, axis_b, extent_b), (axis_b, axis_a, extent_a))
                for tick in ticks[tick_axis]
                    coordinate = surface_axis_coordinate(projection, tick_axis, tick)
                    abs(coordinate) <= surface_half_extent(projection, tick_axis) + 1.0f-4 || continue
                    add_line!(grid_batch, Point2f[
                            surface_project_cube(projection, surface_face_point(fixed_axis, fixed_value, tick_axis, coordinate, other_axis, -other_extent)),
                            surface_project_cube(projection, surface_face_point(fixed_axis, fixed_value, tick_axis, coordinate, other_axis, other_extent))
                        ], style.grid_color, style.grid_width, SOLID)
                end
            end
        end

        if style.show_box
            for index in 1:4
                add_line!(grid_batch, Point2f[corners[index], corners[mod1(index + 1, 4)]],
                    style.axis_color, style.axis_width, SOLID)
            end
        end
    end

    draw_lines(current_backend(), grid_batch, projection_matrix; anti_aliasing_width=style.anti_aliasing_width)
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
    state::SurfaceState, style::SurfaceStyle)::TriangleMesh

    primitives = Plot3Primitive[]
    light = surface_light_direction(projection)
    cap = surface_export_cap(elements, state, style)

    for element in elements
        element isa AbstractPlot3Element || continue
        element.muted && continue
        collect_plot3_element!(primitives, element, projection, state, style, light; cap=cap)
    end

    # **Stable**, and that is load-bearing. A surface contributes each facet's fill and then its
    # mesh lines at exactly the same depth, relying on the lines being emitted after the fill they
    # belong to. Julia's default sort is not stable, so an unstable sort here would scatter some
    # facets' edges behind their own fills — an intermittent, camera-angle-dependent flicker of
    # missing mesh lines, which is a miserable thing to track down later.
    sort!(primitives; by=primitive -> primitive.depth, alg=MergeSort)

    mesh = TriangleMesh()
    for primitive in primitives
        emit_plot3_primitive!(mesh, primitive)
    end
    return mesh
end

"""
    surface_gpu_parts(elements, projection, state, style) -> (geometries, layers, screen_primitives)

What the GPU pass draws: the geometry of every element that has it, keyed for the GPU's buffers,
the layers (a textured globe, which writes its own depth), and the projected primitives of every
element without geometry, sorted far to near (stable, as on the CPU).
"""
function surface_gpu_parts(elements::Vector{<:AbstractPlotElement}, projection::SurfaceProjection,
    state::SurfaceState, style::SurfaceStyle)
    geometries = Tuple{UInt,Plot3Geometry}[]
    primitives = Plot3Primitive[]
    layers = AbstractPlot3Layer[]
    light = surface_light_direction(projection)
    for element in elements
        element isa AbstractPlot3Element || continue
        element.muted && continue
        count = length(layers)
        collect_plot3_layers!(layers, element, projection, state, style, light)
        length(layers) > count && continue
        geometry = cached_plot3_geometry(element, state, style)
        if geometry === nothing
            collect_plot3_primitives!(primitives, element, projection, state, style, light)
        else
            push!(geometries, (plot3_geometry_key(element, state, style), geometry))
        end
    end
    sort!(primitives; by=primitive -> primitive.depth, alg=MergeSort)
    return (geometries, layers, primitives)
end

"""
The most triangles an element keeps: limited only in a vector export over
`PLOT3_VECTOR_TRIANGLE_BUDGET`.
"""
surface_export_cap(elements::Vector{<:AbstractPlotElement}, state::SurfaceState, style::SurfaceStyle)::Int =
    vector_output(current_backend()) ? plot3_vector_cap(elements, state, style) : typemax(Int)

"""
    build_surface_draws(elements, projection, state, style) -> Vector{Union{TriangleMesh,AbstractPlot3Layer}}

What `build_surface_mesh` builds, cut where the elements' layers sort into it: the mesh of everything
behind the first layer, the layer, the mesh of what lies between it and the next, and so on. With no
layers it is the one mesh.
"""
function build_surface_draws(elements::Vector{<:AbstractPlotElement}, projection::SurfaceProjection,
    state::SurfaceState, style::SurfaceStyle)::Vector{Union{TriangleMesh,AbstractPlot3Layer}}

    primitives = Plot3Primitive[]
    layers = AbstractPlot3Layer[]
    light = surface_light_direction(projection)
    cap = surface_export_cap(elements, state, style)
    for element in elements
        element isa AbstractPlot3Element || continue
        element.muted && continue
        collect_plot3_element!(primitives, element, projection, state, style, light; cap=cap)
        collect_plot3_layers!(layers, element, projection, state, style, light)
    end
    # Stable, for the reason `build_surface_mesh` gives.
    sort!(primitives; by=primitive -> primitive.depth, alg=MergeSort)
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
        push!(draws, mesh, layer)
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
function plot3_geometry(element::SurfaceElement, state::SurfaceState, style::SurfaceStyle)::Plot3Geometry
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
function draw_surface_tick_labels(projection::SurfaceProjection, style::SurfaceStyle,
    ticks::NTuple{3,Vector{Float32}}, projection_matrix::Mat4{Float32})

    style.show_tick_labels || return

    font = get_default_font()
    center = surface_project_cube(projection, (0.0f0, 0.0f0, 0.0f0))
    tick_batch = LineBatch()
    axis_names = (style.x_label, style.y_label, style.z_label)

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
        format = surface_tick_formats(style)[axis]
        for tick in ticks[axis]
            coordinate = surface_axis_coordinate(projection, axis, tick)
            abs(coordinate) <= surface_half_extent(projection, axis) + 1.0f-4 || continue

            point = surface_face_point(axis, coordinate, axis_a, low[axis_a], axis_b, low[axis_b])
            anchor = surface_project_cube(projection, point)

            add_line!(tick_batch, Point2f[anchor,
                    Point2f(anchor[1] + away_x * SURFACE_TICK_LENGTH, anchor[2] + away_y * SURFACE_TICK_LENGTH)],
                style.axis_color, style.axis_width, SOLID)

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

# ── Turning it with the mouse ─────────────────────────────────────────────────

"""
How far a drag across the full width (or height) of the plot turns it: half a turn.

The same rate mplot3d uses, and it is the rate that makes the gesture feel like a hand on the
object rather than a scrollbar: the far corner of the box follows the cursor at roughly the speed
the cursor moves.
"""
const SURFACE_DRAG_TURN = Float32(π)

"""
    begin_surface_drag(state, cursor_x, cursor_y) -> SurfaceState

Remember where a turn started, unless one is already in progress. See `SurfaceDragAnchor`.
"""
begin_surface_drag(state::SurfaceState, cursor_x::Float32, cursor_y::Float32)::SurfaceState =
    state.drag_anchor === nothing ?
    SurfaceState(state; drag_anchor=SurfaceDragAnchor(cursor_x, cursor_y, state.azimuth, state.elevation)) :
    state

"""
    end_surface_drag(state) -> SurfaceState

Forget where the turn started — what a release leaves behind. The camera stays where the drag put
it; only the anchor goes, so the next press starts a new turn from here.
"""
end_surface_drag(state::SurfaceState)::SurfaceState =
    state.drag_anchor === nothing ? state : SurfaceState(state; drag_anchor=nothing)

"""
    surface_drag_rotation(state, cursor_x, cursor_y, width, height) -> SurfaceState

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
function surface_drag_rotation(state::SurfaceState, cursor_x::Float32, cursor_y::Float32,
    width::Float32, height::Float32)::SurfaceState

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

    return SurfaceState(state; azimuth=azimuth, elevation=elevation)
end

"""
Left-press and drag turns the surface, and Ctrl/Cmd + scroll or a pinch zooms it.

The drag has to *start* inside the plot to count, which is what keeps a drag that began on a
neighbouring control from turning the surface as it passes over — and, once it has started, the
cursor may leave the plot without letting go of it, as a rotate drag should.
"""
function detect_click(
    view::SurfacePlotView,
    mouse_state::InputState,
    x::Float32,
    y::Float32,
    width::Float32,
    height::Float32,
    parent_z::Int32
)::Union{ClickResult,Nothing}

    # Ctrl/Cmd + scroll and a pinch zoom the camera, as every plot zooms. Plain scroll is left to
    # whatever the plot sits in.
    zooming_scroll = mouse_state.scroll_y != 0.0f0 && is_command_key(mouse_state.modifier_keys)
    if (zooming_scroll || is_pinching(mouse_state)) &&
       hit_test(x, y, width, height, Float32(mouse_state.x), Float32(mouse_state.y))
        factor = is_pinching(mouse_state) ? pinch_zoom_factor(mouse_state) : scroll_zoom_factor(mouse_state)
        zoom = clamp(view.state.zoom / factor, SURFACE_MIN_ZOOM, SURFACE_MAX_ZOOM)
        return ClickResult(Int32(parent_z + 1), () -> view.on_state_change(SurfaceState(view.state; zoom=zoom)))
    end

    if !mouse_state.is_dragging[LeftButton]
        # Released: drop the anchor, so the next press turns from where this one left off.
        view.state.drag_anchor === nothing || view.on_state_change(end_surface_drag(view.state))
        return nothing
    end

    drag_start = mouse_state.drag_start_position[LeftButton]
    drag_start === nothing && return nothing
    start_x = Float32(drag_start[1]) - x
    start_y = Float32(drag_start[2]) - y
    (0.0f0 <= start_x <= width && 0.0f0 <= start_y <= height) || return nothing

    rotate_action() = handle_surface_rotate_drag(view, mouse_state, width, height)
    return ClickResult(Int32(parent_z + 1), rotate_action)
end

"""
Apply one frame of a rotate drag: anchor the turn if this is its first frame, then put the camera
where the cursor's total travel says it should be.

Nothing is reported when that leaves the state as it was, so a press without motion — and a hand
resting mid-drag — costs neither a state change nor a redraw.
"""
function handle_surface_rotate_drag(view::SurfacePlotView, mouse_state::InputState,
    width::Float32, height::Float32)

    cursor_x = Float32(mouse_state.x)
    cursor_y = Float32(mouse_state.y)

    anchored = begin_surface_drag(view.state, cursor_x, cursor_y)
    turned = surface_drag_rotation(anchored, cursor_x, cursor_y, width, height)

    unchanged = turned.azimuth == view.state.azimuth &&
                turned.elevation == view.state.elevation &&
                view.state.drag_anchor !== nothing
    unchanged && return nothing

    view.on_state_change(turned)
    return nothing
end
