"""
How many triangles a 3D plot puts into an SVG or PDF before it reduces them.

Every triangle is a polygon in the file, and a reader draws each one: a model of a million facets
makes a document of a hundred megabytes that takes a minute to open, and shows nothing at the size
it is printed that a tenth of them would not. Above this the largest elements are reduced
(`plot3_vector_cap`), and a warning says so. Set it with `PLOT3_VECTOR_TRIANGLE_BUDGET[] = n`.
Only exports are reduced; the screen draws everything.
"""
const PLOT3_VECTOR_TRIANGLE_BUDGET = Ref(150_000)

"""
    plot3_vector_cap(elements, state, style) -> Int

The most triangles any one element keeps in a vector export: `typemax(Int)` within the budget,
otherwise the level that fills it with every element at `min(its count, cap)`.

A cap rather than one fraction for all: a model of 24 facets costs nothing in the file and cut by the
same fraction as a pattern of 30 000 it is not a model any more. Under a cap the small elements keep
everything and the budget left goes to the large ones, which are the ones that can spare it. An
element without geometry is not reduced, and not counted.
"""
function plot3_vector_cap(elements::Vector{<:AbstractPlotElement}, state::Plot3State,
    style::Plot3Style)::Int
    counts = Int[]
    for element in elements
        element isa AbstractPlot3Element || continue
        plot_element_muted(element) && continue
        geometry = as_plot3_element(element -> cached_plot3_geometry(element, state, style), element)
        geometry === nothing || push!(counts, plot3_triangle_count(geometry))
    end
    total = sum(counts; init=0)
    budget = PLOT3_VECTOR_TRIANGLE_BUDGET[]
    total <= budget && return typemax(Int)

    log_warning("A 3D plot of " * string(total) * " triangles is over the export budget of " * string(budget) *
                " (`PLOT3_VECTOR_TRIANGLE_BUDGET`); its largest elements are reduced for this export.")
    # Water-filling: smallest first, each taking all it has while that is under an even share of
    # what is left; the first that does not sets the level.
    sort!(counts)
    remaining = budget
    for (index, count) in enumerate(counts)
        level = remaining ÷ (length(counts) - index + 1)
        count > level && return max(level, 1)
        remaining -= count
    end
    return typemax(Int)
end

const PLOT3_DECIMATED_CACHE = Dict{Tuple{UInt,Int},Plot3Geometry}()

"""
    decimated_plot3_geometry(key, geometry, target) -> Plot3Geometry

`decimate_plot3_geometry`, kept by the geometry's key and the target: an export of the same plot
again, or its next page, does not redo it.
"""
function decimated_plot3_geometry(key::UInt, geometry::Plot3Geometry, target::Int)::Plot3Geometry
    length(PLOT3_DECIMATED_CACHE) >= PLOT3_GEOMETRY_CACHE_SIZE && empty!(PLOT3_DECIMATED_CACHE)
    return get!(() -> decimate_plot3_geometry(geometry, target), PLOT3_DECIMATED_CACHE, (key, target))
end

"""
    decimate_plot3_geometry(geometry, target) -> Plot3Geometry

About `target` triangles that look like `geometry`'s, by **vertex clustering**: space is cut into
cubes, every corner in a cube moves to the mean of the corners there, and a triangle whose corners
end up in fewer than three cubes has collapsed and is dropped. The cube size is searched for, a few
passes, until the count lands near the target.

Chosen over an edge-collapse simplifier because it needs no connectivity — the geometry is a soup
of triangles — and is a few linear passes. It is not shape-preserving in detail: a feature smaller
than a cube is gone, and a thin sliver can turn over (and be culled from the side it used to face).
At a reduction a print can afford, that is detail no reader would see.

Each triangle keeps its colour and cull flag; an edge survives with its triangle, its ends moved
with the corners.
"""
function decimate_plot3_geometry(geometry::Plot3Geometry, target::Int)::Plot3Geometry
    count = plot3_triangle_count(geometry)
    (target >= count || count == 0) && return geometry
    target = max(target, 1)

    extent = plot3_point_extent(geometry.positions)
    extent === nothing && return geometry
    span = maximum(extent[2] - extent[1])
    span > 0.0f0 || return geometry

    # A closed surface of area A tiled by cubes of side h has about 2A/h² triangles left; A scales
    # as span², so start from h = span·√(2/target) and correct by the count each pass gives.
    cell = span * sqrt(2.0f0 / target)
    best = geometry
    for _ in 1:8
        result = cluster_plot3_geometry(geometry, extent[1], cell)
        kept = plot3_triangle_count(result)
        if kept <= target
            best = result
            kept >= 0.7 * target && break
        end
        # Fewer triangles than wanted: smaller cubes; too many: larger.
        cell *= Float32(sqrt(max(kept, 1) / target))
    end
    return best
end

"""
One clustering pass at cube size `cell`, the grid anchored at `origin`.
"""
function cluster_plot3_geometry(geometry::Plot3Geometry, origin::Point3f, cell::Float32)::Plot3Geometry
    cube(point) = (floor(Int, (point[1] - origin[1]) / cell),
        floor(Int, (point[2] - origin[2]) / cell),
        floor(Int, (point[3] - origin[3]) / cell))

    sums = Dict{NTuple{3,Int},Tuple{Vec3f,Int}}()
    for point in geometry.positions
        all(isfinite, point) || continue
        key = cube(point)
        total, number = get(sums, key, (Vec3f(0, 0, 0), 0))
        sums[key] = (total + Vec3f(point), number + 1)
    end
    representative(point) = (entry = sums[cube(point)]; Point3f(entry[1] / entry[2]))

    result = Plot3Geometry()
    edge = 1
    edge_count = plot3_edge_count(geometry)
    for triangle in 1:plot3_triangle_count(geometry)
        base = 3 * triangle - 2
        a, b, c = geometry.positions[base], geometry.positions[base+1], geometry.positions[base+2]
        keep = all(isfinite, a) && all(isfinite, b) && all(isfinite, c)
        if keep
            cube_a, cube_b, cube_c = cube(a), cube(b), cube(c)
            keep = cube_a != cube_b && cube_b != cube_c && cube_a != cube_c
        end
        keep && push_plot3_triangle!(result, representative(a), representative(b), representative(c),
            geometry.colors[triangle], geometry.cull[triangle])

        while edge <= edge_count && geometry.edge_anchors[edge] == triangle
            if keep
                push_plot3_edge!(result, representative(geometry.edge_positions[2*edge-1]),
                    representative(geometry.edge_positions[2*edge]),
                    geometry.edge_colors[edge], geometry.edge_widths[edge])
            end
            edge += 1
        end
    end
    return result
end
