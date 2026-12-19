"""
What a 3D element draws, before any camera: lit triangles and the edges drawn over them, in the
plot's **data** coordinates.

The other half of the element interface, beside `collect_plot3_primitives!`. That one projects
while it collects, so all of it is redone every frame the camera moves; this is built once per
content (`cached_plot3_geometry`) and then either

- **uploaded** and drawn by the GPU with a depth buffer (`plot3_gpu_draw.jl`), so turning the plot
  costs one draw call and no work per facet on the CPU, or
- **projected and sorted** on the CPU for a vector export (`project_plot3_geometry!`), which has no
  depth buffer — the same primitives, the same stable sort, as every other 3D element.

Both read the same triangles, so what is exported is what was on screen.

Each triangle is three consecutive `positions`, wound counter-clockwise seen from its front; that
front is what `cull` keeps (a triangle seen edge-on, or with no area, is kept). Its colour is the
unlit one: the plot's light shades it, on the GPU and off it, by `plot3_facet_shade`.

An **edge** belongs to the triangle it was pushed after (`edge_anchors`): it is drawn at that
triangle's depth straight after it, and only when it is — a mesh line on a culled facet is hidden
with the facet. Anchors never decrease, which is what lets a single walk put each edge after its
triangle.
"""
struct Plot3Geometry
    positions::Vector{Point3f}
    colors::Vector{Vec4{Float32}}
    cull::Vector{Bool}
    edge_positions::Vector{Point3f}
    edge_colors::Vector{Vec4{Float32}}
    edge_widths::Vector{Float32}
    edge_anchors::Vector{Int32}
end

Plot3Geometry() = Plot3Geometry(Point3f[], Vec4{Float32}[], Bool[], Point3f[], Vec4{Float32}[],
    Float32[], Int32[])

plot3_triangle_count(geometry::Plot3Geometry)::Int = length(geometry.colors)
plot3_edge_count(geometry::Plot3Geometry)::Int = length(geometry.edge_anchors)

"""Append a triangle, its corners counter-clockwise seen from the front `cull` keeps."""
function push_plot3_triangle!(geometry::Plot3Geometry, a, b, c, color::Vec4{Float32}, cull::Bool)
    push!(geometry.positions, Point3f(a...), Point3f(b...), Point3f(c...))
    push!(geometry.colors, color)
    push!(geometry.cull, cull)
    return geometry
end

"""Append an edge drawn with the triangle pushed last (see `Plot3Geometry`)."""
function push_plot3_edge!(geometry::Plot3Geometry, a, b, color::Vec4{Float32}, width::Float32)
    anchor = plot3_triangle_count(geometry)
    anchor > 0 || throw(ArgumentError("an edge belongs to a triangle; push the triangle first"))
    push!(geometry.edge_positions, Point3f(a...), Point3f(b...))
    push!(geometry.edge_colors, color)
    push!(geometry.edge_widths, width)
    push!(geometry.edge_anchors, Int32(anchor))
    return geometry
end

"""
    plot3_geometry(element, state, style) -> Union{Nothing,Plot3Geometry}

The element's camera-independent geometry, or `nothing` for an element that still projects as it
collects (`collect_plot3_primitives!`). A plot holding any such element is drawn the old way, all
of it, on the CPU: a depth-buffered pass cannot be sorted against a list of screen primitives.
"""
plot3_geometry(::AbstractPlotElement, ::SurfaceState, ::SurfaceStyle)::Union{Nothing,Plot3Geometry} = nothing

"""
Whether `element` has a `plot3_geometry` — asked without building it. A type that defines
`plot3_geometry` says so here too.
"""
has_plot3_geometry(::AbstractPlotElement)::Bool = false

"""
What an element's geometry depends on: its content (`plot3_content_hash`) and the parts of the
plot's state and style that change it. The camera is not among them, which is the point.
"""
plot3_geometry_key(element::AbstractPlotElement, state::SurfaceState, style::SurfaceStyle)::UInt =
    hash((plot3_content_hash(element), state.max_cells, state.show_mesh, style.mesh_color, style.mesh_width))

"""
    plot3_content_hash(element) -> UInt

A hash of everything an element's geometry is made from, **by content**. `Base.hash` will not do:
for a struct holding arrays it goes by the arrays' identity, so a UI that rebuilds its elements every
frame — the usual way — would get a new key every frame and upload its geometry every frame. A type
with `plot3_geometry` defines this over its arrays with `plot3_bits_hash`.
"""
plot3_content_hash(element::AbstractPlotElement)::UInt = hash(element)

"""
    plot3_bits_hash(data, h=FNV offset) -> UInt64

FNV-1a over the raw bits of an array of plain 32-bit values (`Float32`, `Point3f`, `NTuple{3,Int32}`
…), every one of them — exact, unlike `Base.hash` on a large array, which samples a few entries and
would leave a stale model on screen after an edit it missed (see `polyline_data_hash`).
"""
function plot3_bits_hash(data::AbstractArray, h::UInt64=0xcbf29ce484222325)::UInt64
    prime = 0x00000100000001b3
    words = reinterpret(UInt32, vec(data))
    h = (h ⊻ UInt64(length(words))) * prime
    @inbounds for word in words
        h = (h ⊻ UInt64(word)) * prime
    end
    return h
end

"""
How many elements' geometry is kept. A scene is a handful of elements, and an entry for a big model
is its triangles; enough for a few scenes alternating, not a memory of every frame's.
"""
const PLOT3_GEOMETRY_CACHE_SIZE = 32

const PLOT3_GEOMETRY_CACHE = Dict{UInt,Tuple{Plot3Geometry,Int}}()
const PLOT3_GEOMETRY_USE = Ref(0)

"""
    cached_plot3_geometry(element, state, style) -> Union{Nothing,Plot3Geometry}

`plot3_geometry`, built once per `plot3_geometry_key` and kept, the least recently used dropped
first. Render thread only.
"""
function cached_plot3_geometry(element::AbstractPlotElement, state::SurfaceState,
    style::SurfaceStyle)::Union{Nothing,Plot3Geometry}
    has_plot3_geometry(element) || return nothing
    return cached_plot3_geometry(plot3_geometry_key(element, state, style)) do
        plot3_geometry(element, state, style)
    end
end

"""
    cached_plot3_geometry(build, key) -> Union{Nothing,Plot3Geometry}

The cache under any key: `build()` the first time `key` is seen (a `nothing` is not kept). For
geometry that is not an element's in a `SurfacePlot` — a `PatternPlot`'s shell, whose key holds the
pattern's scale and view limits.
"""
function cached_plot3_geometry(build::Function, key::UInt)::Union{Nothing,Plot3Geometry}
    use = (PLOT3_GEOMETRY_USE[] += 1)
    entry = get(PLOT3_GEOMETRY_CACHE, key, nothing)
    if entry !== nothing
        PLOT3_GEOMETRY_CACHE[key] = (entry[1], use)
        return entry[1]
    end
    geometry = build()
    geometry === nothing && return nothing
    if length(PLOT3_GEOMETRY_CACHE) >= PLOT3_GEOMETRY_CACHE_SIZE
        oldest = argmin(key -> PLOT3_GEOMETRY_CACHE[key][2], keys(PLOT3_GEOMETRY_CACHE))
        delete!(PLOT3_GEOMETRY_CACHE, oldest)
    end
    PLOT3_GEOMETRY_CACHE[key] = (geometry, use)
    return geometry
end

clear_plot3_geometry_cache!() = empty!(PLOT3_GEOMETRY_CACHE)

"""
    project_plot3_geometry!(primitives, geometry, projection, light, shading)

The CPU's way of drawing `geometry`: every triangle projected, culled and shaded, at the depth of its
centre, each edge after its triangle at the same depth — the order `build_surface_mesh`'s stable
sort keeps. What a vector export draws, and what a plot draws when one of its elements has no
geometry of its own.
"""
function project_plot3_geometry!(primitives::Vector{Plot3Primitive}, geometry::Plot3Geometry,
    projection::SurfaceProjection, light::NTuple{3,Float32}, shading::Float32)

    view = projection.view
    positions = geometry.positions
    edge = 1
    edge_count = plot3_edge_count(geometry)

    for triangle in 1:plot3_triangle_count(geometry)
        base = 3 * triangle - 2
        a = surface_cube_point(projection, positions[base]...)
        b = surface_cube_point(projection, positions[base+1]...)
        c = surface_cube_point(projection, positions[base+2]...)

        depths = (surface_depth_cube(projection, a), surface_depth_cube(projection, b),
            surface_depth_cube(projection, c))
        visible = all(isfinite, depths)
        normal = plot3_triangle_normal(a, b, c)
        if visible && geometry.cull[triangle]
            visible = normal[1] * view[1] + normal[2] * view[2] + normal[3] * view[3] >= 0.0f0
        end

        depth = (depths[1] + depths[2] + depths[3]) / 3.0f0
        screen_a = surface_project_cube(projection, a)
        screen_b = surface_project_cube(projection, b)
        screen_c = surface_project_cube(projection, c)
        if visible
            color = geometry.colors[triangle]
            shade = plot3_facet_shade(normal, light, shading)
            push!(primitives, plot3_triangle(depth, screen_a, screen_b, screen_c,
                Vec4{Float32}(color[1] * shade, color[2] * shade, color[3] * shade, color[4])))
        end

        while edge <= edge_count && geometry.edge_anchors[edge] == triangle
            if visible
                from = surface_project(projection, geometry.edge_positions[2*edge-1]...)
                to = surface_project(projection, geometry.edge_positions[2*edge]...)
                push!(primitives, plot3_segment(depth, from, to, geometry.edge_widths[edge],
                    geometry.edge_colors[edge]))
            end
            edge += 1
        end
    end
    return primitives
end

"""
    collect_plot3_element!(primitives, element, projection, state, style, light)

One element's primitives, from its geometry when it has one and its own collection otherwise.
Geometry of more than `cap` triangles is reduced to about that many (`plot3_vector_cap`).
"""
function collect_plot3_element!(primitives::Vector{Plot3Primitive}, element::AbstractPlotElement,
    projection::SurfaceProjection, state::SurfaceState, style::SurfaceStyle, light::NTuple{3,Float32};
    cap::Int=typemax(Int))
    geometry = cached_plot3_geometry(element, state, style)
    if geometry !== nothing && plot3_triangle_count(geometry) > cap
        geometry = decimated_plot3_geometry(plot3_geometry_key(element, state, style), geometry, cap)
    end
    geometry === nothing ?
    collect_plot3_primitives!(primitives, element, projection, state, style, light) :
    project_plot3_geometry!(primitives, geometry, projection, light, style.shading)
    return primitives
end

"""
The x/y footprint and the z extent of a set of points, the two questions a 3D element answers
(`get_element_bounds`, `plot3_value_range`), in one walk.
"""
function plot3_point_extent(points)
    low = Point3f(Inf32, Inf32, Inf32)
    high = Point3f(-Inf32, -Inf32, -Inf32)
    for point in points
        all(isfinite, point) || continue
        low = min.(low, point)
        high = max.(high, point)
    end
    low[1] <= high[1] || return nothing
    return (low, high)
end
