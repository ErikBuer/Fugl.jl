# ── The coordinates an element's points are given in ─────────────────────────
#
# A 3D plot's world is Cartesian. An element may hand its points in another system — `coords` on
# `Scatter3Element`, `Line3Element` and `Vector3Element` — and they are converted on the way in:
#
# | `coords`       | a point is      | angles                                       |
# |----------------|-----------------|----------------------------------------------|
# | `:cartesian`   | (x, y, z)       |                                              |
# | `:spherical`   | (r, θ, φ)       | θ from +z, φ from +x — `PatternElement`'s    |
# | `:cylindrical` | (ρ, φ, z)       | φ from +x                                    |
#
# Why a property of the element and not a conversion the caller does: on a plot whose radius is a
# *scale* (`SphericalAxes`, `CylindricalAxes`) the radial coordinate is a value — a gain in dBi —
# and only the plot knows where that value is drawn. Converted by the caller it would be a length,
# and the information that it was a value would be gone. So the radius passes through the plot's
# radial map (`Plot3RadialMap`) when the element's system is the axes' own, and is a length
# otherwise.
#
# Only points are converted: the segment between two points is straight in the world, so a curve in
# (r, θ, φ) follows its arc only as closely as it is sampled.

"""The coordinate systems an element's points may be given in."""
const PLOT3_COORDINATES = (:cartesian, :spherical, :cylindrical)

"""
    plot3_check_coordinates(coords) -> Symbol

`coords` if it names a system `PLOT3_COORDINATES` knows, an `ArgumentError` otherwise — so a typo
fails where it was written rather than drawing Cartesian points silently.
"""
function plot3_check_coordinates(coords::Symbol)::Symbol
    coords in PLOT3_COORDINATES || throw(ArgumentError(string(
        "coords must be one of ", plot3_coordinate_names(), ", not :", String(coords))))
    return coords
end

# The names written out symbol by symbol: interpolating the tuple shows it, a run-time dispatch
# that `juliac --trim` rejects.
function plot3_coordinate_names()::String
    names = "("
    for (index, coords) in enumerate(PLOT3_COORDINATES)
        names = string(names, index == 1 ? ":" : ", :", String(coords))
    end
    return string(names, ")")
end

"""
How a radial coordinate becomes a distance: through a scale (`active`), the way a pattern's value
does — `(value − r_min)/(r_max − r_min)`, clipped, with a non-finite value at the centre — or
unchanged, as a length.
"""
struct Plot3RadialMap
    active::Bool
    r_min::Float32
    r_max::Float32
end

"""The radial map that leaves a radius a length."""
const PLOT3_LENGTH_RADIUS = Plot3RadialMap(false, 0.0f0, 1.0f0)

plot3_radius(map::Plot3RadialMap, value::Real)::Float32 =
    map.active ? pattern_radius(value, map.r_min, map.r_max) : Float32(value)

"""
    plot3_coordinate_point(coords, point, map) -> Point3f

A point given in `coords` as a Cartesian point, its radius through `map`.
"""
function plot3_coordinate_point(coords::Symbol, point, map::Plot3RadialMap)::Point3f
    coords === :cartesian && return Point3f(point[1], point[2], point[3])
    if coords === :spherical
        radius = plot3_radius(map, point[1])
        direction = pattern_direction(Float32(point[2]), Float32(point[3]))
        return Point3f(radius * direction[1], radius * direction[2], radius * direction[3])
    end
    radius = plot3_radius(map, point[1])
    sin_phi, cos_phi = sincos(Float32(point[2]))
    return Point3f(radius * cos_phi, radius * sin_phi, point[3])
end

"""
    plot3_coordinate_vector(coords, origin, vector) -> Vec3f

A vector given by its components in the local basis of `coords` at `origin` — (r̂, θ̂, φ̂) for
spherical, (ρ̂, φ̂, ẑ) for cylindrical — as a Cartesian vector. That is how a field is written in
those systems: a polarisation on a pattern is (0, E_θ, E_φ) wherever it is.
"""
function plot3_coordinate_vector(coords::Symbol, origin, vector)::Vec3f
    coords === :cartesian && return Vec3f(vector[1], vector[2], vector[3])
    if coords === :spherical
        sin_theta, cos_theta = sincos(Float32(origin[2]))
        sin_phi, cos_phi = sincos(Float32(origin[3]))
        r_hat = Vec3f(sin_theta * cos_phi, sin_theta * sin_phi, cos_theta)
        theta_hat = Vec3f(cos_theta * cos_phi, cos_theta * sin_phi, -sin_theta)
        phi_hat = Vec3f(-sin_phi, cos_phi, 0.0f0)
        return vector[1] * r_hat + vector[2] * theta_hat + vector[3] * phi_hat
    end
    sin_phi, cos_phi = sincos(Float32(origin[2]))
    rho_hat = Vec3f(cos_phi, sin_phi, 0.0f0)
    phi_hat = Vec3f(-sin_phi, cos_phi, 0.0f0)
    return vector[1] * rho_hat + vector[2] * phi_hat + Vec3f(0.0f0, 0.0f0, vector[3])
end

"""
    plot3_world_points(coords, frame, points, map) -> Vector{Point3f}

Points given in `coords` within `frame`, in the plot's world. `points` itself when there is nothing
to do — Cartesian in the identity frame, the usual case — so nothing is copied.
"""
function plot3_world_points(coords::Symbol, frame::Frame3, points::Vector{Point3f},
    map::Plot3RadialMap)::Vector{Point3f}
    coords === :cartesian && return frame_points(frame, points)
    return [frame_point(frame, plot3_coordinate_point(coords, point, map)) for point in points]
end

"""
    plot3_radial_extent(coords, element_coords, points) -> Union{Nothing,Tuple{Float32,Float32}}

The radial coordinates `points` hold when they are given in the axes' own system `coords` — what an
auto-scaled radial axis follows — and `nothing` when they are given in another.
"""
plot3_radial_extent(coords::Symbol, element_coords::Symbol, points)::Union{Nothing,Tuple{Float32,Float32}} =
    coords === element_coords ? plot3_finite_range(point[1] for point in points) : nothing
