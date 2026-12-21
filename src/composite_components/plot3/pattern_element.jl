"""
Radius of the shell the graticule is drawn on, in box coordinates.

Half of `SURFACE_BOX_SPAN`, so a value at the plot's outer limit touches the unit box that
[`SurfaceProjection`](@ref) is built around and the two families measure the same space.
"""
const PATTERN_RADIUS = SURFACE_BOX_SPAN / 2.0f0

"""
    PatternElement(values; theta_range=(0, π), phi_range=(0, 2π), frame, size=1, r_min, r_max,
        colormap=:viridis, alpha=1, max_cells, show_cut_faces=true, label, muted, hovered)

A quantity sampled over direction, on a regular (θ, φ) grid, drawn as a radius in every direction —
a radiation pattern. The element of a `SphericalPlot`, and at home in any `Plot3`: placed by a
`frame` beside the model of what carries it.

`values` is indexed `values[θ, φ]`: the **first** index runs along the polar angle and the second
along the azimuth, the same "first index across" convention `SurfaceElement` uses. The angles are
the ones directional work is written in: **θ from +z** (0 at the pole, π/2 at the equator) and
**φ from +x**, so a direction is `(sinθcosφ, sinθsinφ, cosθ)` — boresight-up, θ the angle off
boresight, which is what `ArrayRadiation.Kspace` produces. Both ranges are **ends inclusive**: a
full turn is `range(0, 2π, length=n)`, whose last sample closes the shell onto the first.

# The scale

The radius is `size · (value − r_min)/(r_max − r_min)`, clipped, with a non-finite value (a null
computed as `-Inf`) at the origin. Nothing here is decibels: the unit of `values` is yours.

- On `SphericalAxes` a limit left `nothing` is the axes' — the scale the rings are read on, which
  the user zooms — and the shell is `size = 1`.
- Anywhere else a limit left `nothing` is the data's own extent, and `size` is in the scene's
  units. Give two patterns the same `r_min`, `r_max` and `size` to compare them, and the plot
  `BoxAxes(; equal_axes=true)`: a pattern stretched axis by axis is no longer the pattern.

A limit given here always wins, so on `SphericalAxes` a pattern with its own limits is not read on
the rings.

# Placing it

`frame` (a `Frame3`) turns and moves the pattern: a pattern computed boresight-up in the antenna's
coordinates is drawn as it is, with the frame saying where the antenna is and which way it looks —
`vehicle * mount` for an antenna on something that moves. `alpha` below 1 draws it see-through.

# Partial spheres

A pattern defined over half a sphere — most arrays and any ground-plane antenna — passes
`theta_range=(0, π/2)` and is drawn as that half. Where the range stops with the value still above
the floor, the open rim is closed by the face the cut makes (`show_cut_faces`; see
`pattern_geometry.jl`). `SphericalAxes`' `theta_limits`/`phi_limits` restrict the *view* further.
"""
struct PatternElement <: AbstractPlot3Element
    values::Matrix{Float32}
    theta_range::Tuple{Float32,Float32}
    phi_range::Tuple{Float32,Float32}
    frame::Frame3
    size::Float32
    r_min::Union{Nothing,Float32}        # `nothing`: the axes' on `SphericalAxes`, the data's elsewhere
    r_max::Union{Nothing,Float32}
    colormap::Symbol
    alpha::Float32
    max_cells::Int                       # Facets per angular axis after decimation
    show_cut_faces::Bool
    label::String
    muted::Bool
    hovered::Bool
end

function PatternElement(values::AbstractMatrix{<:Real};
    theta_range::Tuple{Real,Real}=(0, π),
    phi_range::Tuple{Real,Real}=(0, 2π),
    frame::Frame3=IDENTITY_FRAME,
    size::Real=1,
    r_min::Union{Nothing,Real}=nothing,
    r_max::Union{Nothing,Real}=nothing,
    colormap::Symbol=:viridis,
    alpha::Real=1,
    max_cells::Integer=PATTERN_DEFAULT_MAX_CELLS,
    show_cut_faces::Bool=true,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::PatternElement
    return PatternElement(Matrix{Float32}(values), plot3_float_range(theta_range), plot3_float_range(phi_range),
        frame, Float32(size), r_min === nothing ? nothing : Float32(r_min),
        r_max === nothing ? nothing : Float32(r_max), colormap, clamp(Float32(alpha), 0.0f0, 1.0f0),
        max(Int(max_cells), 2), show_cut_faces, label, muted, hovered)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function PatternElement(elem::PatternElement;
    values=elem.values, theta_range=elem.theta_range, phi_range=elem.phi_range, frame=elem.frame,
    size=elem.size, r_min=elem.r_min, r_max=elem.r_max, colormap=elem.colormap, alpha=elem.alpha,
    max_cells=elem.max_cells, show_cut_faces=elem.show_cut_faces, label=elem.label,
    muted=elem.muted, hovered=elem.hovered
)::PatternElement
    return PatternElement(values; theta_range, phi_range, frame, size, r_min, r_max, colormap, alpha,
        max_cells, show_cut_faces, label, muted, hovered)
end

toggle_mute(elem::PatternElement) = PatternElement(elem; muted=(!elem.muted))
toggle_hover(elem::PatternElement) = PatternElement(elem; hovered=(!elem.hovered))

"""
How many facets a pattern is drawn with, per angular axis, before it is decimated.

Higher than `SURFACE_DEFAULT_MAX_CELLS`, and the difference is visible rather than academic: a
height field is usually smooth at the scale of a cell, while a directional pattern's lobes are
*narrow* — at the surface's cap the main lobe of a modest array comes out with a flat top, because
its peak falls between two sampled rows. Still one draw call of a few tens of thousands of
triangles.
"""
const PATTERN_DEFAULT_MAX_CELLS = 120

"""
    pattern_radius(value, r_min, r_max) -> Float32

Where a value sits between the plot's limits, as a fraction of the shell. A non-finite value — a
null computed as `-Inf`, a gap in measured data — is the inner limit, which is the origin.
"""
function pattern_radius(value::Real, r_min::Float32, r_max::Float32)::Float32
    isfinite(value) || return 0.0f0
    span = r_max - r_min
    span > 0.0f0 || return 0.0f0
    return clamp((Float32(value) - r_min) / span, 0.0f0, 1.0f0)
end

"""
    pattern_direction(theta, phi) -> (x, y, z)

The unit vector at (θ, φ): θ from +z, φ from +x. See [`PatternElement`](@ref) for why this
convention and not another.
"""
function pattern_direction(theta::Float32, phi::Float32)::NTuple{3,Float32}
    sin_theta, cos_theta = sincos(theta)
    sin_phi, cos_phi = sincos(phi)
    return (sin_theta * cos_phi, sin_theta * sin_phi, cos_theta)
end

"""
    pattern_cube_point(radius, theta, phi) -> (x, y, z)

A sample as a point in box coordinates.

**Isotropic**, unlike `surface_cube_point`, which stretches each axis onto its own data range. A
pattern's three axes are one physical space: scaling them separately would turn a sphere into an
ellipsoid and make a symmetric pattern look squashed.
"""
pattern_cube_point(radius::Float32, theta::Float32, phi::Float32)::NTuple{3,Float32} =
    (direction=pattern_direction(theta, phi); ntuple(index -> PATTERN_RADIUS * radius * direction[index], 3))

"""
    pattern_sample_angles(range, count, max_count) -> (indices, angles)

Which samples along one angular axis are drawn, and the angle each sits at.

Strided through `surface_sample_indices` — the same decimation the surface uses, for the same
reason — and, like every other range here, **ends inclusive**.

That last part is what closes the shell. A pattern over a full turn is written
`range(0, 2π, length=n)`, whose first and last samples are the same direction, so the last facet
lands on the first and the seam closes by construction. A caller who instead drops the endpoint
(`range(0, 2π, length=n+1)[1:end-1]`) gets a slit down the shell — visible, and fixed by passing
the closing sample rather than by this guessing which convention was meant.
"""
function pattern_sample_angles(range::Tuple{Float32,Float32}, count::Int, max_count::Int)
    indices = surface_sample_indices(count, max_count)
    angles = Float32[surface_sample_position(range, index, count) for index in indices]
    return (indices, angles)
end

"""
    pattern_limits(element, axes) -> (r_min, r_max)

The values a pattern's radius is read between on `axes`: its own where it gives them, the axes'
on `SphericalAxes` (already resolved, auto-scaling included), the data's own extent otherwise.
"""
function pattern_limits(element::PatternElement, axes::Union{Nothing,AbstractAxes3})::Tuple{Float32,Float32}
    if element.r_min !== nothing && element.r_max !== nothing
        r_min, r_max = element.r_min, element.r_max
    else
        fallback = axes isa SphericalAxes ? (axes.r_min, axes.r_max) :
                   something(plot3_finite_range(element.values), (0.0f0, 1.0f0))
        r_min = something(element.r_min, fallback[1])
        r_max = something(element.r_max, fallback[2])
    end
    r_max > r_min && return (r_min, r_max)
    return (r_min, r_min + 1.0f0)
end

"""The directions `axes` show: `SphericalAxes`' view limits, the whole sphere elsewhere."""
pattern_view_limits(axes::AbstractAxes3) =
    axes isa SphericalAxes ? (axes.theta_limits, axes.phi_limits) : (PLOT3_FULL_THETA, PLOT3_FULL_PHI)

"""
The values an auto-scaled `SphericalAxes` follows: the pattern's, unless it reads its own limits.
"""
plot3_radial_range(element::PatternElement, coords::Symbol)::Union{Nothing,Tuple{Float32,Float32}} =
    coords === :spherical && (element.r_min === nothing || element.r_max === nothing) ?
    plot3_finite_range(element.values) : nothing

"""
The samples drawn — decimated to `max_cells` per axis and inside the axes' view limits — as their
indices and angles along θ and φ. Samples outside the limits are dropped whole rather than clipped:
at the sampling a pattern is drawn with a cell is a degree or so, and a ragged edge a cell wide is a
better trade than clipping arithmetic on every facet. The cut faces close the rims of what is left.
"""
function pattern_samples(element::PatternElement, axes::AbstractAxes3)
    theta_limits, phi_limits = pattern_view_limits(axes)
    function shown(range, count, limits)
        indices, angles = pattern_sample_angles(range, count, element.max_cells)
        kept = [pattern_angle_in_limits(angle, limits) for angle in angles]
        return (indices[kept], angles[kept])
    end
    return (shown(element.theta_range, size(element.values, 1), theta_limits),
        shown(element.phi_range, size(element.values, 2), phi_limits))
end

"""
Whether a sampled angle is one of the directions the view shows.
"""
pattern_angle_in_limits(angle::Float32, limits::Tuple{Float32,Float32})::Bool =
    angle >= limits[1] - 1.0f-4 && angle <= limits[2] + 1.0f-4

"""
Where a value at (θ, φ) is drawn, in the plot's data space.
"""
pattern_point(element::PatternElement, limits::Tuple{Float32,Float32}, value::Real,
    theta::Float32, phi::Float32)::Point3f =
    frame_point(element.frame,
        (element.size * pattern_radius(value, limits[1], limits[2])) .* pattern_direction(theta, phi))

"""
Every drawn sample's point, the origin included (a pattern's cut faces and nulls reach it).
"""
function pattern_points(element::PatternElement)
    limits = pattern_limits(element, nothing)
    (theta_indices, theta_angles), (phi_indices, phi_angles) = pattern_samples(element, BoxAxes())
    points = Point3f[element.frame.origin]
    for (theta_slot, theta_index) in enumerate(theta_indices), (phi_slot, phi_index) in enumerate(phi_indices)
        push!(points, pattern_point(element, limits, element.values[theta_index, phi_index],
            theta_angles[theta_slot], phi_angles[phi_slot]))
    end
    return points
end

"""
The footprint of the drawn shell as placed — what `BoxAxes` fit. (`SphericalAxes` fit their shell,
whatever the pattern spans.)
"""
function get_element_bounds(element::PatternElement)::Tuple{Float32,Float32,Float32,Float32}
    extent = plot3_point_extent(pattern_points(element))
    extent === nothing && return (0.0f0, 1.0f0, 0.0f0, 1.0f0)
    return (extent[1][1], extent[2][1], extent[1][2], extent[2][2])
end

function plot3_value_range(element::PatternElement)::Union{Nothing,Tuple{Float32,Float32}}
    extent = plot3_point_extent(pattern_points(element))
    extent === nothing && return nothing
    return (extent[1][3], extent[2][3])
end

has_plot3_geometry(::PatternElement)::Bool = true

# The limits, which may be `nothing`, one at a time: a tuple holding a `Union` is not a concrete type,
# and hashing one is a call `juliac --trim` cannot resolve. Then two tuples, as one this long is
# hashed through a call inference gives up following.
plot3_content_hash(element::PatternElement)::UInt =
    hash((plot3_bits_hash(element.values), element.theta_range, element.phi_range, element.frame, element.size),
        hash((element.colormap, element.alpha, element.max_cells, element.show_cut_faces),
            hash(element.r_min, hash(element.r_max))))

"""
What a pattern's shell is built from: its content, by value (`plot3_bits_hash` — a UI rebuilding its
elements every frame must not rebuild the shell), the limits and view it is read with on these axes,
and the parts of the state and style that change it. Not the camera's angles.
"""
plot3_geometry_key(element::PatternElement, state::Plot3State, style::Plot3Style)::UInt =
    hash((:pattern, plot3_content_hash(element), pattern_limits(element, state.axes),
        pattern_view_limits(state.axes), state.show_mesh, style.mesh_color, style.mesh_width))

"""
The shell, through `push_pattern_shell!`: triangles culled by their winding, coloured from the
corners that have a value, closed by cut faces where the angular range stops — each placed by the
element's frame and size, on the scale `pattern_limits` gives on the plot's axes.
"""
function plot3_geometry(element::PatternElement, state::Plot3State, style::Plot3Style)::Plot3Geometry
    geometry = Plot3Geometry()
    theta_count, phi_count = size(element.values)
    (theta_count >= 2 && phi_count >= 2) || return geometry
    limits = pattern_limits(element, state.axes)
    theta, phi = pattern_samples(element, state.axes)
    return push_pattern_shell!(geometry, element.values, theta, phi,
        (value, theta, phi) -> pattern_point(element, limits, value, theta, phi),
        element.frame.origin,
        direction -> frame_direction(element.frame, direction),
        values -> pattern_value_color(element.colormap, values, limits[1], limits[2]; alpha=element.alpha);
        mesh_color=state.show_mesh ? style.mesh_color : nothing, mesh_width=style.mesh_width,
        cut_faces=element.show_cut_faces)
end
