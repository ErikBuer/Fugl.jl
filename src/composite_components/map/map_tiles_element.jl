"""
The map: the `day` tiles, and with a `sun` (the unit direction toward it in Earth-fixed coordinates,
as `GlobeElement` takes it) the `night` tiles on the far side. Its extent is the whole planet, so a
plot holding it fits to −180…180 × −90…90 until zoomed.
"""
struct MapTilesElement <: AbstractPlotElement
    day::GlobeTileSet
    night::Union{Nothing,GlobeTileSet}
    sun::Union{Nothing,NTuple{3,Float32}}
    label::String
    muted::Bool
    hovered::Bool
end

MapTilesElement(day::GlobeTileSet; night::Union{Nothing,GlobeTileSet}=nothing, sun=nothing,
    label::String="", muted::Bool=false, hovered::Bool=false)::MapTilesElement =
    MapTilesElement(day, night, globe_unit_direction(sun), label, muted, hovered)

"""Copy-constructor: rebuild with selected fields replaced."""
MapTilesElement(elem::MapTilesElement; day=elem.day, night=elem.night, sun=elem.sun, label=elem.label,
    muted=elem.muted, hovered=elem.hovered)::MapTilesElement =
    MapTilesElement(day, night, globe_unit_direction(sun), label, muted, hovered)

toggle_mute(elem::MapTilesElement) = MapTilesElement(elem; muted=(!elem.muted))
toggle_hover(elem::MapTilesElement) = MapTilesElement(elem; hovered=(!elem.hovered))

get_element_bounds(::MapTilesElement)::Tuple{Float32,Float32,Float32,Float32} = (-180.0f0, 180.0f0, -90.0f0, 90.0f0)

"""The largest angle one cell of a tile's grid spans [°] — what the terminator is bent at."""
const MAP_GRID_STEP_DEG = 2.0

"""The cosine of the Sun's angle from the vertical at `longitude`, `latitude` [°]; 1 without a Sun."""
function map_sun_cosine(sun::Union{Nothing,NTuple{3,Float32}}, longitude::Real, latitude::Real)::Float32
    sun === nothing && return 1.0f0
    normal = globe_surface_normal(deg2rad(longitude), deg2rad(latitude))
    return normal[1] * sun[1] + normal[2] * sun[2] + normal[3] * sun[3]
end

"""The tiles of `level` that the view `bounds` (degrees) overlaps, as (row, column) pairs."""
function map_visible_tiles(level::Int, bounds::Rectangle)::Vector{Tuple{Int,Int}}
    rows, columns = globe_tile_grid(level)
    span = 180.0 / 2^level
    column_range = max(0, floor(Int, (bounds.x+180)/span)):min(columns-1, floor(Int, (bounds.x+bounds.width+180)/span))
    row_range = max(0, floor(Int, (90-(bounds.y+bounds.height))/span)):min(rows-1, floor(Int, (90-bounds.y)/span))
    return vec([(row, column) for row in row_range, column in column_range])
end

"""Tile `key` of the map as screen geometry: a grid of `MAP_GRID_STEP_DEG` cells over its extent."""
function map_tile_batch(element::MapTilesElement, key::GlobeTileKey, data_to_screen::D)::GlobeTileBatch where {D}
    span = 180.0 / 2^key.level
    steps = max(1, ceil(Int, span / MAP_GRID_STEP_DEG))
    north = 90.0 - key.row * span
    west = -180.0 + key.column * span
    side = steps + 1
    positions = Vector{Point2f}(undef, side * side)
    texcoords = Vector{Vec2f}(undef, side * side)
    lights = Vector{Vec2f}(undef, side * side)
    for i in 0:steps, j in 0:steps
        index = i * side + j + 1
        latitude = north - span * i / steps
        longitude = west + span * j / steps
        positions[index] = Point2f(data_to_screen(Float32(longitude), Float32(latitude))...)
        texcoords[index] = Vec2f(i / steps, j / steps)
        lights[index] = Vec2f(1.0f0, map_sun_cosine(element.sun, longitude, latitude))
    end
    indices = NgonFace{3,UInt32}[]
    for i in 0:(steps-1), j in 0:(steps-1)
        north_west = i * side + j
        south_west = (i + 1) * side + j
        push!(indices, NgonFace{3,UInt32}((south_west, south_west + 1, north_west + 1)),
            NgonFace{3,UInt32}((north_west + 1, north_west, south_west)))
    end
    return GlobeTileBatch(key, positions, texcoords, lights, zeros(Float32, side * side), indices)
end

"""
On SVG and PDF: one cell per degree in view, coloured from level 0 of the tiles and lit as the
textured map is (`globe_sunlit_color`).
"""
function map_cell_mesh(element::MapTilesElement, data_to_screen::D, bounds::Rectangle)::TriangleMesh where {D}
    mesh = TriangleMesh()
    day = globe_facet_colors(element.day)
    day === nothing && return mesh
    night = element.sun === nothing || element.night === nothing ? nothing : globe_facet_colors(element.night)
    longitude_cells, latitude_cells = size(day)
    cell_width = 360.0 / longitude_cells
    cell_height = 180.0 / latitude_cells
    first_column = max(1, floor(Int, (bounds.x + 180) / cell_width) + 1)
    last_column = min(longitude_cells, ceil(Int, (bounds.x + bounds.width + 180) / cell_width))
    first_row = max(1, floor(Int, (bounds.y + 90) / cell_height) + 1)
    last_row = min(latitude_cells, ceil(Int, (bounds.y + bounds.height + 90) / cell_height))
    alpha = element.muted ? 0.4f0 : 1.0f0
    corner(longitude, latitude) = Point2f(data_to_screen(Float32(longitude), Float32(latitude))...)
    for latitude_cell in first_row:last_row, longitude_cell in first_column:last_column
        west = -180 + (longitude_cell - 1) * cell_width
        south = -90 + (latitude_cell - 1) * cell_height
        day_color = day[longitude_cell, latitude_cell]
        rgb = if element.sun === nothing
            (day_color[1], day_color[2], day_color[3])
        else
            night_color = night === nothing ? Vec4{Float32}(0, 0, 0, 1) : night[longitude_cell, latitude_cell]
            globe_sunlit_color((day_color[1], day_color[2], day_color[3]), (night_color[1], night_color[2], night_color[3]),
                map_sun_cosine(element.sun, west + cell_width / 2, south + cell_height / 2))
        end
        add_quad!(mesh, corner(west, south), corner(west + cell_width, south),
            corner(west + cell_width, south + cell_height), corner(west, south + cell_height), Vec4{Float32}(rgb..., alpha))
    end
    return mesh
end

function draw_plot_element_culled(element::MapTilesElement, data_to_screen::D, transform::PlotTransform,
    projection_matrix::Mat4{Float32}, style::PlotStyle, effective_bounds::Rectangle) where {D}
    if vector_output(current_backend())
        draw_triangle_mesh(current_backend(), map_cell_mesh(element, data_to_screen, effective_bounds), projection_matrix)
        return
    end
    # The level whose texels are at least as fine as the plot's pixels, along the finer axis.
    pixels_per_degree = max(abs(transform.scale[1]), abs(transform.scale[2])) * render_scale()
    level = globe_tile_level(element.day, pixels_per_degree * 180 / π)
    batches = [map_tile_batch(element, GlobeTileKey(element.day, level, row, column), data_to_screen)
               for (row, column) in map_visible_tiles(level, effective_bounds)]
    layer = GlobeLayer(0.0f0, batches, element.sun === nothing ? nothing : element.night, element.sun !== nothing,
        element.muted ? 0.4f0 : 1.0f0)
    draw_plot3_layer(current_backend(), layer, projection_matrix)
    return
end
