"""
A planet in a 3D plot: an ellipsoid of revolution about the z axis, wrapped in an equirectangular
picture cut into tiles (`GlobeTileSet`, `globe_tiles.jl`), sorted with everything else in the box
(see `plot3_element.jl`) — so an orbit drawn behind it is hidden by it, and one in front is not.

The frame is Earth-centred, Earth-fixed: x through latitude 0, longitude 0; y through 0, 90° E; z
through the north pole. Latitudes are **geodetic** — the angle of the surface normal, which is what a
map's latitude is — so on an ellipsoid a point is placed by `globe_surface_point`, not by scaling a
sphere. With `polar_radius == equatorial_radius` it is a sphere.

**Day and night.** Without a `sun` the whole surface is the `day` picture, lit by the plot's light
like everything else. With one — the unit direction toward the Sun, in the plot's frame — the side
facing it is the day picture lit by the Sun, the side away from it the `night` picture (city lights),
and between them a twilight band of about ±6° (`globe_sunlit_color`).

**How it is drawn.** On screen, as a layer of textured tiles (`GlobeLayer`, `globe_texture_draw.jl`):
the level the view's resolution calls for, only the tiles in view and facing the camera, each loaded
in the background while the coarser tile above it stands in. It is drawn first in the plot's depth
pass, each corner carrying its own depth, so the depth buffer decides what it hides. An SVG or PDF has no textures, so there it is drawn
as one coloured facet per degree (`GLOBE_FACET_CELLS`), each sorted at the middle of the globe along
its own line of sight (`globe_chord_middle_depth`) — the same rule, per facet.
"""
struct GlobeElement <: AbstractPlot3Element
    day::GlobeTileSet
    night::Union{Nothing,GlobeTileSet}
    sun::Union{Nothing,NTuple{3,Float32}}
    center::Point3f
    equatorial_radius::Float32
    polar_radius::Float32
    label::String
    muted::Bool
    hovered::Bool
end

function GlobeElement(day::GlobeTileSet;
    night::Union{Nothing,GlobeTileSet}=nothing,
    sun=nothing,
    center::Point3f=Point3f(0, 0, 0),
    equatorial_radius::Real=1.0f0,
    polar_radius::Real=equatorial_radius,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::GlobeElement
    return GlobeElement(day, night, globe_unit_direction(sun), center, Float32(equatorial_radius),
        Float32(polar_radius), label, muted, hovered)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function GlobeElement(elem::GlobeElement;
    day=elem.day,
    night=elem.night,
    sun=elem.sun,
    center=elem.center,
    equatorial_radius=elem.equatorial_radius,
    polar_radius=elem.polar_radius,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)::GlobeElement
    return GlobeElement(day, night, globe_unit_direction(sun), center, Float32(equatorial_radius),
        Float32(polar_radius), label, muted, hovered)
end

globe_unit_direction(::Nothing) = nothing
function globe_unit_direction(direction)::NTuple{3,Float32}
    length = sqrt(Float32(direction[1])^2 + Float32(direction[2])^2 + Float32(direction[3])^2)
    length > 0.0f0 || throw(ArgumentError("the direction toward the Sun has no length"))
    return (Float32(direction[1]) / length, Float32(direction[2]) / length, Float32(direction[3]) / length)
end

toggle_mute(elem::GlobeElement) = GlobeElement(elem; muted=(!elem.muted))
toggle_hover(elem::GlobeElement) = GlobeElement(elem; hovered=(!elem.hovered))

"""The x/y footprint: the equator's circle."""
get_element_bounds(element::GlobeElement)::Tuple{Float32,Float32,Float32,Float32} =
    (element.center[1] - element.equatorial_radius, element.center[1] + element.equatorial_radius,
        element.center[2] - element.equatorial_radius, element.center[2] + element.equatorial_radius)

"""Pole to pole."""
plot3_value_range(element::GlobeElement)::Union{Nothing,Tuple{Float32,Float32}} =
    (element.center[3] - element.polar_radius, element.center[3] + element.polar_radius)

#TODO not verified
"""
    globe_surface_point(longitude, latitude, equatorial_radius, polar_radius) -> NTuple{3,Float64}

The point at geodetic `latitude` and `longitude` [rad] on the surface of an ellipsoid of revolution,
relative to its centre — the standard geodetic-to-Cartesian conversion at zero height:
`N = a² / √(a² cos²φ + b² sin²φ)`, then `(N cos φ cos λ, N cos φ sin λ, (b²/a²) N sin φ)`.
"""
function globe_surface_point(longitude::Real, latitude::Real, equatorial_radius::Real,
    polar_radius::Real)::NTuple{3,Float64}
    a = Float64(equatorial_radius)
    b = Float64(polar_radius)
    sin_latitude, cos_latitude = sincos(Float64(latitude))
    sin_longitude, cos_longitude = sincos(Float64(longitude))
    prime_vertical = a^2 / sqrt(a^2 * cos_latitude^2 + b^2 * sin_latitude^2)
    return (prime_vertical * cos_latitude * cos_longitude,
        prime_vertical * cos_latitude * sin_longitude,
        (b^2 / a^2) * prime_vertical * sin_latitude)
end

"""The outward unit normal of the ellipsoid at geodetic `latitude`, `longitude` [rad] — which is what geodetic latitude means."""
function globe_surface_normal(longitude::Real, latitude::Real)::NTuple{3,Float32}
    sin_latitude, cos_latitude = sincos(Float64(latitude))
    sin_longitude, cos_longitude = sincos(Float64(longitude))
    return (Float32(cos_latitude * cos_longitude), Float32(cos_latitude * sin_longitude), Float32(sin_latitude))
end

#TODO not verified
"""
    globe_sunlit_color(day, night, sun_cosine) -> (r, g, b)

A point's colour with the Sun at `sun_cosine` — the cosine of its angle from the surface normal, so
1 overhead, 0 on the horizon, negative below it. The day picture is lit by the Sun, brightened toward
the terminator (`√cos`) so the day side stays readable well into the evening; it gives way to the
night picture across a twilight band of `smoothstep(−0.1, 0.1, cos)`, about ±6° around the
terminator.

**The fragment shader in `globe_texture_draw.jl` is this function again** — change both together, or
the screen and an exported figure light the planet differently.
"""
function globe_sunlit_color(day::NTuple{3,Float32}, night::NTuple{3,Float32}, sun_cosine::Float32)::NTuple{3,Float32}
    t = clamp((sun_cosine + 0.1f0) / 0.2f0, 0.0f0, 1.0f0)
    daylight = t * t * (3.0f0 - 2.0f0 * t)
    brightness = 0.25f0 + 0.75f0 * sqrt(clamp(sun_cosine, 0.0f0, 1.0f0))
    return ntuple(channel -> night[channel] + (day[channel] * brightness - night[channel]) * daylight, 3)
end

"""
    equirectangular_cells(image, longitude_cells, latitude_cells) -> Matrix{Vec4{Float32}}

An equirectangular image — north at the top, 180° W at the left edge, both angles linear in pixels —
reduced to one colour per cell: the mean of the pixels each cell covers, indexed `[longitude,
latitude]` from 180° W and from the south pole. A cell narrower than a pixel takes the pixel it lies
in.

A mean rather than a stride: this is a picture, where a stride keeps one pixel of each cell and turns
a coastline into noise, not data whose peaks must survive.
"""
function equirectangular_cells(image::AbstractMatrix{<:Colorant}, longitude_cells::Integer,
    latitude_cells::Integer)::Matrix{Vec4{Float32}}
    (longitude_cells >= 1 && latitude_cells >= 1) ||
        throw(ArgumentError("a globe needs at least one cell each way"))
    rows, columns = size(image)
    pixel_range(cell, cells, pixels) =
        (low = fld((cell - 1) * pixels, cells) + 1; low:max(low, fld(cell * pixels, cells)))

    cells = Matrix{Vec4{Float32}}(undef, longitude_cells, latitude_cells)
    for latitude_cell in 1:latitude_cells
        # Counted from the south; the image's rows from the north.
        from_north = pixel_range(latitude_cells - latitude_cell + 1, latitude_cells, rows)
        for longitude_cell in 1:longitude_cells
            red_sum = green_sum = blue_sum = 0.0f0
            for column in pixel_range(longitude_cell, longitude_cells, columns), row in from_north
                pixel = convert(RGB{Float32}, image[row, column])
                red_sum += pixel.r
                green_sum += pixel.g
                blue_sum += pixel.b
            end
            count = Float32(length(from_north) * length(pixel_range(longitude_cell, longitude_cells, columns)))
            cells[longitude_cell, latitude_cell] =
                Vec4{Float32}(red_sum / count, green_sum / count, blue_sum / count, 1.0f0)
        end
    end
    return cells
end

# ── Where the globe is in the box ─────────────────────────────────────────────

"""
The ellipsoid in box coordinates: its centre and, the box scaling each axis on its own, its three
semi-axes.
"""
function globe_cube_frame(element::GlobeElement, projection::SurfaceProjection)
    center = element.center
    cube_center = surface_cube_point(projection, center[1], center[2], center[3])
    cube_radii = (
        surface_cube_point(projection, center[1] + element.equatorial_radius, center[2], center[3])[1] - cube_center[1],
        surface_cube_point(projection, center[1], center[2] + element.equatorial_radius, center[3])[2] - cube_center[2],
        surface_cube_point(projection, center[1], center[2], center[3] + element.polar_radius)[3] - cube_center[3])
    return cube_center, cube_radii
end

"""The point at `longitude`, `latitude` [rad] on `element`, in box coordinates."""
function globe_cube_point(element::GlobeElement, projection::SurfaceProjection, longitude::Real, latitude::Real)
    x, y, z = globe_surface_point(longitude, latitude, element.equatorial_radius, element.polar_radius)
    center = element.center
    return surface_cube_point(projection, center[1] + x, center[2] + y, center[3] + z)
end

"""
The outward normal at `point` of the ellipsoid of semi-axes `radii` about `center`, all in box
coordinates — `q ./ r²`, unnormalized, the gradient of `Σ qᵢ²/rᵢ²`.
"""
globe_cube_normal(point::NTuple{3,Float32}, center::NTuple{3,Float32}, radii::NTuple{3,Float32})::NTuple{3,Float32} =
    ntuple(axis -> (point[axis] - center[axis]) / radii[axis]^2, 3)

"""
Whether the cell with corners `a, b, c, d` — counter-clockwise seen from outside — faces the camera.
Asked across its diagonals rather than along two edges: a polar cell has one edge of zero length.
"""
function globe_cell_faces_camera(projection::SurfaceProjection, a::NTuple{3,Float32}, b::NTuple{3,Float32},
    c::NTuple{3,Float32}, d::NTuple{3,Float32})::Bool
    first_diagonal = c .- a
    second_diagonal = d .- b
    normal = (
        first_diagonal[2] * second_diagonal[3] - first_diagonal[3] * second_diagonal[2],
        first_diagonal[3] * second_diagonal[1] - first_diagonal[1] * second_diagonal[3],
        first_diagonal[1] * second_diagonal[2] - first_diagonal[2] * second_diagonal[1])
    view = projection.view
    return normal[1] * view[1] + normal[2] * view[2] + normal[3] * view[3] > 0.0f0
end

#TODO not verified
"""
    globe_chord_middle_depth(projection, point, center, radii) -> Float32

The depth of the middle of the chord the line of sight through `point` cuts through the ellipsoid
of semi-axes `radii` about `center` (all in box coordinates) — the depth a globe's facet sorts at
when it is drawn as facets.

A facet sorted by its own centre is wrong for anything that hugs the surface. Facets are large (a
degree is 111 km), and seen at a slant a neighbouring facet's centre is tens of kilometres nearer
the viewer than an aircraft 11 km above the ground beside it, so the aircraft is drawn first and
covered. Sorted at the chord's middle instead, the order is exact for every point outside the globe:
such a point on the same line of sight is either in front of the near surface, so nearer than the
middle, or behind the far one, so further — never between. A point on another line of sight does
not overlap the facet, so its order against it does not matter.

The middle of the chord along a line `p + s v` through the quadric `qᵀAq = 1` (`q` from the centre,
`A = diag(1/r²)`) is where `qᵀAq` is least, `s = −(qᵀAv)/(vᵀAv)`, whether or not `p` is on the
surface; `v` being the unit view direction, the depth there is the depth of `p` plus `s`. For a
sphere drawn with equal axes it is the depth of the centre, for every facet — which is what the
textured layer sorts at.
"""
function globe_chord_middle_depth(projection::SurfaceProjection, point::NTuple{3,Float32},
    center::NTuple{3,Float32}, radii::NTuple{3,Float32})::Float32
    view = projection.view
    offset = point .- center
    weights = (1.0f0 / radii[1]^2, 1.0f0 / radii[2]^2, 1.0f0 / radii[3]^2)
    along = offset[1] * weights[1] * view[1] + offset[2] * weights[2] * view[2] + offset[3] * weights[3] * view[3]
    across = view[1]^2 * weights[1] + view[2]^2 * weights[2] + view[3]^2 * weights[3]
    return surface_depth_cube(projection, point) - along / across
end

# ── As facets: SVG and PDF ────────────────────────────────────────────────────

"""
How finely the globe is drawn where it has to be facets, one colour each (an SVG or PDF export):
(longitude, latitude) cells, 1° — about 32 000 polygons on the side facing the camera.
"""
const GLOBE_FACET_CELLS = (360, 180)

"""
A tile set's level 0 reduced to one colour per facet, kept per tile set — `nothing` when its tiles
cannot be read.
"""
const GLOBE_FACET_COLORS = Dict{GlobeTileSet,Union{Nothing,Matrix{Vec4{Float32}}}}()

function globe_facet_colors(tiles::GlobeTileSet)::Union{Nothing,Matrix{Vec4{Float32}}}
    return get!(GLOBE_FACET_COLORS, tiles) do
        rows, columns = globe_tile_grid(0)
        pictures = Matrix{Matrix{RGB{N0f8}}}(undef, rows, columns)
        for row in 1:rows, column in 1:columns
            picture = globe_tile_pixels(GlobeTileKey(tiles, 0, row - 1, column - 1))
            picture === nothing && return nothing
            pictures[row, column] = picture
        end
        mosaic = tile_mosaic(pictures)
        mosaic === nothing && return nothing
        equirectangular_cells(mosaic, GLOBE_FACET_CELLS...)
    end
end

"""
    tile_mosaic(pictures) -> Matrix or nothing

The pictures side by side as they lie in `pictures`, row 1 on top — `nothing` when a row's heights
or a column's widths disagree, which a tile set's level never should.
"""
function tile_mosaic(pictures::Matrix{Matrix{T}})::Union{Nothing,Matrix{T}} where {T}
    heights = Int[size(pictures[row, 1], 1) for row in axes(pictures, 1)]
    widths = Int[size(pictures[1, column], 2) for column in axes(pictures, 2)]
    for row in axes(pictures, 1), column in axes(pictures, 2)
        size(pictures[row, column]) == (heights[row], widths[column]) || return nothing
    end
    mosaic = Matrix{T}(undef, sum(heights), sum(widths))
    top = 0
    for row in axes(pictures, 1)
        left = 0
        for column in axes(pictures, 2)
            picture = pictures[row, column]
            for j in axes(picture, 2), i in axes(picture, 1)
                mosaic[top+i, left+j] = picture[i, j]
            end
            left += widths[column]
        end
        top += heights[row]
    end
    return mosaic
end

"""
On a backend with textures, nothing: the globe is a layer (`collect_plot3_layers!`). On SVG and PDF,
one quad per cell facing the camera, coloured from level 0 of the tiles, each at the middle of the
globe along its line of sight. Every corner of the grid is projected once.
"""
function collect_plot3_primitives!(primitives::Vector{Plot3Primitive}, element::GlobeElement,
    projection::SurfaceProjection, state::Plot3State, style::Plot3Style,
    light::NTuple{3,Float32})

    vector_output(current_backend()) || return primitives
    day = globe_facet_colors(element.day)
    day === nothing && return primitives
    night = element.sun === nothing || element.night === nothing ? nothing : globe_facet_colors(element.night)

    longitude_cells, latitude_cells = size(day)
    corner_count = (longitude_cells + 1, latitude_cells + 1)
    cube = Matrix{NTuple{3,Float32}}(undef, corner_count)
    screen = Matrix{Point2f}(undef, corner_count)
    for latitude_index in 1:corner_count[2], longitude_index in 1:corner_count[1]
        point = globe_cube_point(element, projection, -π + 2π * (longitude_index - 1) / longitude_cells,
            -π / 2 + π * (latitude_index - 1) / latitude_cells)
        cube[longitude_index, latitude_index] = point
        screen[longitude_index, latitude_index] = surface_project_cube(projection, point)
    end
    cube_center, cube_radii = globe_cube_frame(element, projection)

    alpha = element.muted ? 0.4f0 : 1.0f0
    for latitude_cell in 1:latitude_cells, longitude_cell in 1:longitude_cells
        a = (longitude_cell, latitude_cell)
        b = (longitude_cell + 1, latitude_cell)
        c = (longitude_cell + 1, latitude_cell + 1)
        d = (longitude_cell, latitude_cell + 1)
        globe_cell_faces_camera(projection, cube[a...], cube[b...], cube[c...], cube[d...]) || continue

        cell_center = (cube[a...] .+ cube[b...] .+ cube[c...] .+ cube[d...]) ./ 4.0f0
        day_color = day[longitude_cell, latitude_cell]
        rgb = if element.sun === nothing
            shade = plot3_facet_shade(globe_cube_normal(cell_center, cube_center, cube_radii), light, style.shading)
            (day_color[1] * shade, day_color[2] * shade, day_color[3] * shade)
        else
            normal = globe_surface_normal(-π + 2π * (longitude_cell - 0.5) / longitude_cells,
                -π / 2 + π * (latitude_cell - 0.5) / latitude_cells)
            sun_cosine = normal[1] * element.sun[1] + normal[2] * element.sun[2] + normal[3] * element.sun[3]
            night_color = night === nothing ? Vec4{Float32}(0, 0, 0, 1) : night[longitude_cell, latitude_cell]
            globe_sunlit_color((day_color[1], day_color[2], day_color[3]),
                (night_color[1], night_color[2], night_color[3]), sun_cosine)
        end
        push!(primitives, Plot3Quad(globe_chord_middle_depth(projection, cell_center, cube_center, cube_radii),
            screen[a...], screen[b...], screen[c...], screen[d...], Vec4{Float32}(rgb..., alpha)))
    end
    return primitives
end

# ── As textured tiles: the screen ─────────────────────────────────────────────

"""
The largest angle one cell of a tile's grid spans [rad]. The texture carries the detail, so the
grid only has to carry the shape: at 2° the chord is a kilometre inside the surface, below a pixel
until the view is a few hundred kilometres across.
"""
const GLOBE_GRID_STEP = deg2rad(2.0)

"""
One tile of the globe as it is drawn: the tile, its grid's corners on screen, where each corner is in
the tile's picture (`(s, t)`: `s` down its rows from the north edge, `t` along its columns from the
west edge — a Julia image matrix is uploaded rows first), how each corner is lit (the plot's light,
and the cosine of the Sun's angle from the surface normal), how near the viewer it is (as
`surface_depth_cube`, for the 3D plot's depth buffer; zero on a flat map), and the triangles of the cells that face
the camera and are on screen.
"""
struct GlobeTileBatch
    key::GlobeTileKey
    positions::Vector{Point2f}
    texcoords::Vector{Vec2f}
    lights::Vector{Vec2f}
    depths::Vector{Float32}
    indices::Vector{NgonFace{3,UInt32}}
end

"""
The globe as a texture layer: its tiles, the night tiles and whether the Sun is lit at all, how
opaque it is, and the depth it sorts at — its centre's, exact for anything outside it.
"""
struct GlobeLayer <: AbstractPlot3Layer
    depth::Float32
    batches::Vector{GlobeTileBatch}
    night::Union{Nothing,GlobeTileSet}
    sunlit::Bool
    alpha::Float32
end

plot3_layer_depth(layer::GlobeLayer)::Float32 = layer.depth

"""
The level the view needs: where the globe is drawn densest, the middle of its disc, a radian of its
surface covers `scale × radius` points of the plot, which is that many times the render scale in
pixels.
"""
function globe_view_level(element::GlobeElement, projection::SurfaceProjection, cube_radii::NTuple{3,Float32})::Int
    pixels_per_radian = projection.scale * maximum(abs, cube_radii) * render_scale()
    return globe_tile_level(element.day, pixels_per_radian)
end

"""Whether the screen rectangle spanned by `points` overlaps `area` grown by half its size each way."""
function globe_cell_on_screen(area::Rectangle, points::Point2f...)::Bool
    margin_x = area.width / 2.0f0
    margin_y = area.height / 2.0f0
    minimum(p -> p[1], points) <= area.x + area.width + margin_x || return false
    maximum(p -> p[1], points) >= area.x - margin_x || return false
    minimum(p -> p[2], points) <= area.y + area.height + margin_y || return false
    return maximum(p -> p[2], points) >= area.y - margin_y
end

"""
    globe_tile_batch(element, projection, key, light, shading, cube_center, cube_radii) -> Union{Nothing,GlobeTileBatch}

Tile `key` as it is drawn now, or `nothing` when none of it faces the camera on screen.
"""
function globe_tile_batch(element::GlobeElement, projection::SurfaceProjection, key::GlobeTileKey,
    light::NTuple{3,Float32}, shading::Float32, cube_center::NTuple{3,Float32},
    cube_radii::NTuple{3,Float32})::Union{Nothing,GlobeTileBatch}

    span = globe_tile_span(key.level)
    steps = max(1, ceil(Int, span / GLOBE_GRID_STEP))
    north = π / 2 - key.row * span
    west = -π + key.column * span
    side = steps + 1

    cube = Vector{NTuple{3,Float32}}(undef, side * side)
    positions = Vector{Point2f}(undef, side * side)
    texcoords = Vector{Vec2f}(undef, side * side)
    lights = Vector{Vec2f}(undef, side * side)
    depths = Vector{Float32}(undef, side * side)
    sun = element.sun
    for i in 0:steps, j in 0:steps
        index = i * side + j + 1
        latitude = north - span * i / steps
        longitude = west + span * j / steps
        point = globe_cube_point(element, projection, longitude, latitude)
        cube[index] = point
        positions[index] = surface_project_cube(projection, point)
        depths[index] = surface_depth_cube(projection, point)
        texcoords[index] = Vec2f(i / steps, j / steps)
        shade = plot3_facet_shade(globe_cube_normal(point, cube_center, cube_radii), light, shading)
        sun_cosine = if sun === nothing
            1.0f0
        else
            normal = globe_surface_normal(longitude, latitude)
            normal[1] * sun[1] + normal[2] * sun[2] + normal[3] * sun[3]
        end
        lights[index] = Vec2f(shade, sun_cosine)
    end

    indices = NgonFace{3,UInt32}[]
    for i in 0:(steps-1), j in 0:(steps-1)
        # Corner indices of the cell (zero-based), counter-clockwise seen from outside: west to east
        # along its south edge, then north.
        north_west = i * side + j
        south_west = (i + 1) * side + j
        a, b, c, d = south_west, south_west + 1, north_west + 1, north_west
        globe_cell_faces_camera(projection, cube[a+1], cube[b+1], cube[c+1], cube[d+1]) || continue
        globe_cell_on_screen(projection.area, positions[a+1], positions[b+1], positions[c+1], positions[d+1]) || continue
        push!(indices, NgonFace{3,UInt32}((a, b, c)), NgonFace{3,UInt32}((c, d, a)))
    end
    isempty(indices) && return nothing
    return GlobeTileBatch(key, positions, texcoords, lights, depths, indices)
end

"""
On a backend with textures, the globe as one `GlobeLayer`: every tile of the level the view needs
that faces the camera on screen. On SVG and PDF nothing — it is facets there.
"""
function collect_plot3_layers!(layers::Vector{AbstractPlot3Layer}, element::GlobeElement,
    projection::SurfaceProjection, state::Plot3State, style::Plot3Style,
    light::NTuple{3,Float32})

    vector_output(current_backend()) && return layers
    cube_center, cube_radii = globe_cube_frame(element, projection)
    level = globe_view_level(element, projection, cube_radii)
    rows, columns = globe_tile_grid(level)
    batches = GlobeTileBatch[]
    for row in 0:(rows-1), column in 0:(columns-1)
        batch = globe_tile_batch(element, projection, GlobeTileKey(element.day, level, row, column),
            light, style.shading, cube_center, cube_radii)
        batch === nothing || push!(batches, batch)
    end
    push!(layers, GlobeLayer(surface_depth_cube(projection, cube_center), batches,
        element.sun === nothing ? nothing : element.night, element.sun !== nothing,
        element.muted ? 0.4f0 : 1.0f0))
    return layers
end
