"""
A field of arrows in three dimensions: each one an origin and a vector from it.

The two are kept apart rather than stored as a pair of endpoints because that is what the data
usually is — a position and a quantity measured there — and because `scale` then means something:
the arrows can be lengthened or shortened together without the origins moving, which is the only
way a field of very small or very large vectors can be drawn at all.

Each arrow is a shaft and a head. The shaft is cut into short pieces, each sorted at its own depth
(`VECTOR3_SHAFT_PIECE_LENGTH`), so an arrow from inside a pattern's lobe out through its shell is
hidden inside and seen outside. Sorted as one piece by its midpoint, a shaft from the origin was drawn
whole on one side or the other, and its base showed through the lobe it starts in. Nothing is clipped:
a piece crossing a surface is still drawn whole, so the error is at most a piece long.
`line_style` patterns the shaft only; a dashed head would not read as a head.

**Placed by a frame.** `frame` (a `Frame3`, the identity by default) takes origins and vectors given
in a body's own coordinates into the plot's: the origins are moved and turned with it, the vectors
only turned — so a vector out of a vehicle's nose stays out of its nose however the vehicle is
placed, and `scale` and the magnitudes are what they were. `coords` says what the origins are —
`:cartesian`, `:spherical` (r, θ, φ) or `:cylindrical` (ρ, φ, z) — and then the vectors are
components in the local basis there: (r̂, θ̂, φ̂) or (ρ̂, φ̂, ẑ).

The head is a **cone** (`vector3_cone!`), solid and lit like a surface's facets, `head_size` screen
points long whatever the axes, so every arrow on a plot has the same head. It is built in the box,
not on the screen, because a cone is what still says which way an arrow goes when it points at the
camera: seen end on it is a disc, where a flat head had no direction left to point along. A head built in the box and projected would vanish whenever an arrow pointed
near the camera, which is exactly when a reader most needs to see which way it goes.
"""
struct Vector3Element <: AbstractPlot3Element
    origins::Vector{Point3f}
    vectors::Vector{Point3f}
    scale::Float32                   # Multiplies every vector before it is drawn
    color::Vec4{Float32}
    colormap::Symbol
    value_range::Tuple{Float32,Float32}
    color_by_magnitude::Bool
    width::Float32                   # Shaft width, screen points
    head_size::Float32               # Cone length, screen points; its radius is `VECTOR3_HEAD_RADIUS_FRACTION` of that
    line_style::LinePattern          # The shaft's; the head is always filled
    frame::Frame3                    # Where origins and vectors are given: the plot's, by default
    coords::Symbol                   # :cartesian, :spherical or :cylindrical
    label::String
    muted::Bool
    hovered::Bool
end

const VECTOR3_DEFAULT_WIDTH = 1.5f0
const VECTOR3_DEFAULT_HEAD_SIZE = 8.0f0

"""A head's base radius as a fraction of its length: the proportion of a drafting arrowhead."""
const VECTOR3_HEAD_RADIUS_FRACTION = 0.35f0

"""
The longest piece of a shaft, in box units — the box being `SURFACE_BOX_SPAN` across. Shorter than a
pattern's facets (`PATTERN_DEFAULT_MAX_CELLS` round the shell), so each piece sorts against the facets
it passes as a whole shaft cannot. A long arrow is a few dozen segments.
"""
const VECTOR3_SHAFT_PIECE_LENGTH = SURFACE_BOX_SPAN / 64.0f0

"""
How many facets a cone's side is made of. Twelve: a head is a few pixels across, where the
thirteenth is not seen, and it is paid per arrow.
"""
const VECTOR3_CONE_SEGMENTS = 12

function Vector3Element(origins::AbstractVector{<:Point3}, vectors::AbstractVector{<:Point3};
    scale::Real=1.0f0,
    color::Vec4{Float32}=Vec4{Float32}(0.95f0, 0.75f0, 0.30f0, 1.0f0),
    colormap::Symbol=:viridis,
    color_by_magnitude::Bool=false,
    value_range::Union{Nothing,Tuple{Real,Real}}=nothing,
    width::Real=VECTOR3_DEFAULT_WIDTH,
    head_size::Real=VECTOR3_DEFAULT_HEAD_SIZE,
    line_style::LinePattern=SOLID,
    frame::Frame3=IDENTITY_FRAME,
    coords::Symbol=:cartesian,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::Vector3Element

    starts = Vector{Point3f}(origins)
    deltas = Vector{Point3f}(vectors)
    length(starts) == length(deltas) ||
        throw(ArgumentError("a vector field has one vector per origin: $(length(starts)) origins, $(length(deltas)) vectors"))

    resolved_range = if value_range !== nothing
        (Float32(value_range[1]), Float32(value_range[2]))
    else
        something(plot3_finite_range(vector3_magnitude(delta) for delta in deltas), (0.0f0, 1.0f0))
    end

    return Vector3Element(starts, deltas, Float32(scale), color, colormap, resolved_range,
        color_by_magnitude, Float32(width), Float32(head_size), line_style, frame,
        plot3_check_coordinates(coords), label, muted, hovered)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function Vector3Element(elem::Vector3Element;
    origins=elem.origins,
    vectors=elem.vectors,
    scale=elem.scale,
    color=elem.color,
    colormap=elem.colormap,
    value_range=elem.value_range,
    color_by_magnitude=elem.color_by_magnitude,
    width=elem.width,
    head_size=elem.head_size,
    line_style=elem.line_style,
    frame=elem.frame,
    coords=elem.coords,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)::Vector3Element
    return Vector3Element(origins, vectors, scale, color, colormap, value_range,
        color_by_magnitude, width, head_size, line_style, frame, plot3_check_coordinates(coords),
        label, muted, hovered)
end

toggle_mute(elem::Vector3Element) = Vector3Element(elem; muted=(!elem.muted))
toggle_hover(elem::Vector3Element) = Vector3Element(elem; hovered=(!elem.hovered))

"""Length of one vector."""
vector3_magnitude(vector::Point3f)::Float32 = sqrt(vector[1]^2 + vector[2]^2 + vector[3]^2)

"""
Where arrow `index` starts, in the plot's coordinates: converted from `coords` (its radius through
`map`), then placed by `frame`.
"""
vector3_origin(element::Vector3Element, index::Int, map::Plot3RadialMap=PLOT3_LENGTH_RADIUS)::Point3f =
    frame_point(element.frame, plot3_coordinate_point(element.coords, element.origins[index], map))

"""
The scaled tip of arrow `index`, in the plot's coordinates — where it actually reaches, which is what
the box must hold. In `:spherical` or `:cylindrical` the vector's components are in the local basis
at its origin — (r̂, θ̂, φ̂) or (ρ̂, φ̂, ẑ) — so a polarisation on a pattern is (0, E_θ, E_φ).
"""
function vector3_tip(element::Vector3Element, index::Int, map::Plot3RadialMap=PLOT3_LENGTH_RADIUS)::Point3f
    origin = element.origins[index]
    vector = plot3_coordinate_vector(element.coords, origin, element.vectors[index])
    return vector3_origin(element, index, map) + element.scale * frame_direction(element.frame, vector)
end

plot3_radial_range(element::Vector3Element, coords::Symbol)::Union{Nothing,Tuple{Float32,Float32}} =
    plot3_radial_extent(coords, element.coords, element.origins)

"""
The footprint the arrows cover — **tips included**, not just origins. An arrow that left the box
would be drawn outside the frame it is measured against.
"""
function get_element_bounds(element::Vector3Element)::Tuple{Float32,Float32,Float32,Float32}
    indices = eachindex(element.origins)
    x_range = plot3_finite_range(Iterators.flatten((
        (vector3_origin(element, index)[1] for index in indices),
        (vector3_tip(element, index)[1] for index in indices))))
    y_range = plot3_finite_range(Iterators.flatten((
        (vector3_origin(element, index)[2] for index in indices),
        (vector3_tip(element, index)[2] for index in indices))))
    x_range === nothing && return (0.0f0, 1.0f0, 0.0f0, 1.0f0)
    return (x_range[1], x_range[2], y_range[1], y_range[2])
end

"""The heights the arrows reach between them, origins and tips alike."""
function plot3_value_range(element::Vector3Element)::Union{Nothing,Tuple{Float32,Float32}}
    indices = eachindex(element.origins)
    return plot3_finite_range(Iterators.flatten((
        (vector3_origin(element, index)[3] for index in indices),
        (vector3_tip(element, index)[3] for index in indices))))
end

"""
A shaft and a cone per arrow, in the box the surface plot stretches each axis onto.
"""
collect_plot3_primitives!(primitives::Vector{Plot3Primitive}, element::Vector3Element,
    projection::SurfaceProjection, state::Plot3State, style::Plot3Style, light::NTuple{3,Float32}) =
    collect_vector3_arrows!(primitives, element, projection, light, style.shading,
        point -> surface_cube_point(projection, point[1], point[2], point[3]);
        map=plot3_radial_map(state.axes, element.coords))

"""
    collect_vector3_arrows!(primitives, element, projection, light, shading, to_cube)

A shaft and a cone per arrow, each end placed in box coordinates by `to_cube` — the one thing a plot
drawing arrows has to say — and `map`, how a radius in the element's `coords` is drawn on the plot's
axes. Everything else about an arrow is the same wherever it is drawn.

A zero-length arrow contributes nothing: it has no direction, so it has no head to point and no
shaft to draw.
"""
function collect_vector3_arrows!(primitives::Vector{Plot3Primitive}, element::Vector3Element,
    projection::SurfaceProjection, light::NTuple{3,Float32}, shading::Float32, to_cube::Function;
    map::Plot3RadialMap=PLOT3_LENGTH_RADIUS)

    alpha_scale = element.muted ? 0.4f0 : 1.0f0
    value_low, value_high = element.value_range
    value_span = value_high - value_low
    value_span > 0.0f0 || (value_span = 1.0f0)

    for index in eachindex(element.origins)
        origin = vector3_origin(element, index, map)
        tip = vector3_tip(element, index, map)
        all(isfinite, (origin[1], origin[2], origin[3], tip[1], tip[2], tip[3])) || continue

        origin_cube = to_cube(origin)
        tip_cube = to_cube(tip)
        axis = tip_cube .- origin_cube
        length_cube = sqrt(axis[1]^2 + axis[2]^2 + axis[3]^2)
        length_cube > 0.0f0 || continue
        direction = axis ./ length_cube

        color = if element.color_by_magnitude
            normalized = clamp((vector3_magnitude(element.vectors[index]) - value_low) / value_span, 0.0f0, 1.0f0)
            red, green, blue = colormap_color(element.colormap, normalized)
            Vec4{Float32}(red, green, blue, alpha_scale)
        else
            Vec4{Float32}(element.color[1], element.color[2], element.color[3],
                element.color[4] * alpha_scale)
        end

        # Never longer than the arrow it sits on: a short arrow with a full-size head is all head.
        head_length = min(element.head_size / projection.scale, length_cube)
        base_cube = tip_cube .- head_length .* direction

        # The shaft stops at the cone's base rather than running through it to the tip: under a
        # translucent colour, or as a dash poking out past the cone, the overlap shows. Each piece
        # sorts at its own middle; the dash pattern runs on across them.
        shaft_length = length_cube - head_length
        if shaft_length > 0.0f0
            pieces = max(1, ceil(Int, shaft_length / VECTOR3_SHAFT_PIECE_LENGTH))
            phase = 0.0f0
            start_cube = origin_cube
            start_screen = surface_project_cube(projection, start_cube)
            for piece in 1:pieces
                stop_cube = origin_cube .+ (shaft_length * Float32(piece) / Float32(pieces)) .* direction
                stop_screen = surface_project_cube(projection, stop_cube)
                depth = surface_depth_cube(projection, (start_cube .+ stop_cube) ./ 2.0f0)
                phase = push_plot3_line!(primitives, depth, start_screen, stop_screen,
                    element.width, color, element.line_style; phase=phase)
                start_cube, start_screen = stop_cube, stop_screen
            end
        end

        vector3_cone!(primitives, projection, base_cube, direction, head_length,
            VECTOR3_HEAD_RADIUS_FRACTION * head_length, color, light, shading)
    end
    return primitives
end

#TODO not verified
"""
    vector3_cone!(primitives, projection, base, direction, length, radius, color, light, shading)

A solid cone in box coordinates: its base centred on `base`, its tip `length` along the unit
`direction`, lit as a surface's facets are (`surface_facet_shade`'s Lambert mix).

Only the faces turned toward the camera are drawn — a cone is convex, so those never overlap one
another and need no order among themselves — and all of them sort at the cone's centroid. That is
what puts a head in front of its own shaft when the arrow comes toward the viewer and behind it when
the arrow goes away, where the shaft is seen entering the middle of the base.
"""
function vector3_cone!(primitives::Vector{Plot3Primitive}, projection::SurfaceProjection,
    base::NTuple{3,Float32}, direction::NTuple{3,Float32}, length::Float32, radius::Float32,
    color::Vec4{Float32}, light::NTuple{3,Float32}, shading::Float32)

    (length > 0.0f0 && radius > 0.0f0) || return primitives
    dot3(a, b) = a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
    cross3(a, b) = (a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1])
    normalize3(a) = (n = sqrt(dot3(a, a)); a ./ n)

    # Two unit vectors across the axis, from whichever box axis is least parallel to it.
    helper = abs(direction[1]) < 0.9f0 ? (1.0f0, 0.0f0, 0.0f0) : (0.0f0, 1.0f0, 0.0f0)
    across_u = normalize3(cross3(direction, helper))
    across_v = cross3(direction, across_u)

    tip = base .+ length .* direction
    depth = surface_depth_cube(projection, base .+ (0.25f0 * length) .* direction)
    # The side's normal leans back toward the tip by the cone's half-angle.
    slant = sqrt(length^2 + radius^2)
    lean_out, lean_up = length / slant, radius / slant

    shade(normal) = (1.0f0 - shading) + shading * clamp(abs(dot3(normal, light)), 0.0f0, 1.0f0)
    lit(normal) = (s = shade(normal); Vec4{Float32}(color[1] * s, color[2] * s, color[3] * s, color[4]))
    rim(step) = (angle = 2.0f0 * Float32(π) * Float32(step) / Float32(VECTOR3_CONE_SEGMENTS);
        (sin_angle, cos_angle) = sincos(angle);
        cos_angle .* across_u .+ sin_angle .* across_v)

    tip_screen = surface_project_cube(projection, tip)
    base_screen = surface_project_cube(projection, base)
    base_normal = .-direction
    base_faces_viewer = dot3(base_normal, projection.view) > 0.0f0
    base_color = lit(base_normal)

    for step in 0:(VECTOR3_CONE_SEGMENTS-1)
        radial_a, radial_b = rim(step), rim(step + 1)
        corner_a = surface_project_cube(projection, base .+ radius .* radial_a)
        corner_b = surface_project_cube(projection, base .+ radius .* radial_b)
        middle = normalize3(radial_a .+ radial_b)
        side_normal = lean_out .* middle .+ lean_up .* direction
        dot3(side_normal, projection.view) > 0.0f0 &&
            push!(primitives, Plot3Triangle(depth, tip_screen, corner_a, corner_b, lit(side_normal)))
        base_faces_viewer &&
            push!(primitives, Plot3Triangle(depth, base_screen, corner_a, corner_b, base_color))
    end
    return primitives
end
