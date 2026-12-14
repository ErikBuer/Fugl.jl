"""
Radius of the shell the graticule is drawn on, in box coordinates.

Half of `SURFACE_BOX_SPAN`, so a value at the plot's outer limit touches the unit box that
[`SurfaceProjection`](@ref) is built around and the two families measure the same space.
"""
const PATTERN_RADIUS = SURFACE_BOX_SPAN / 2.0f0

"""
A quantity sampled over direction, on a regular (θ, φ) grid — the one thing a `PatternPlot` draws.

`values` is indexed `values[θ, φ]`: the **first** index runs along the polar angle and the second
along the azimuth, which is the same "first index across" convention `SurfaceElement` uses, so a
pattern and a heatmap of the same data need no transpose between them.

The angles are the ones directional work is written in: **θ from +z** (0 at the pole, π/2 at the
equator) and **φ from +x** in the xy plane, so a direction is `(sinθcosφ, sinθsinφ, cosθ)`. For an
antenna that is boresight-up with θ the polar angle off boresight, which is what
`ArrayRadiation.Kspace` produces.

# The unit is yours

Nothing here is decibels, and nothing is gain. `values` is whatever the caller measures —
dBi, V/m, a reflection magnitude, a beam efficiency — and the radial limits in `PatternState` are
in the same unit, exactly as `PolarPlot` leaves `r_min`/`r_max` to its caller. What the plot does
is map that range onto the shell; what the numbers *mean* is named by `PatternStyle.label`.

The choice matters more here than on a flat plot, and it is worth making deliberately: on a linear
radius a sidelobe 20 dB down is a hundredth of the main lobe and simply invisible, which is why
antenna patterns are conventionally drawn on a dB scale with the floor well below the peak. That is
a choice about the data and its limits, not something this component imposes.

# Partial spheres

`theta_range` and `phi_range` are the extents the two dimensions are spread over, **ends
inclusive**. A pattern defined over half a sphere — which most arrays and any ground-plane antenna
is — passes `theta_range=(0, π/2)` and is drawn as that half, with the graticule following it. See
`PatternState` for restricting the *view* to less than the data covers.
"""
struct PatternElement <: AbstractPlotElement
    values::Matrix{Float32}
    theta_range::Tuple{Float32,Float32}
    phi_range::Tuple{Float32,Float32}
    colormap::Symbol
    label::String
    muted::Bool
    hovered::Bool
end

function PatternElement(values::AbstractMatrix{<:Real};
    theta_range::Tuple{Real,Real}=(0, π),
    phi_range::Tuple{Real,Real}=(0, 2π),
    colormap::Symbol=:viridis,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::PatternElement
    return PatternElement(Matrix{Float32}(values),
        (Float32(theta_range[1]), Float32(theta_range[2])),
        (Float32(phi_range[1]), Float32(phi_range[2])),
        colormap, label, muted, hovered)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function PatternElement(elem::PatternElement;
    values=elem.values,
    theta_range=elem.theta_range,
    phi_range=elem.phi_range,
    colormap=elem.colormap,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)::PatternElement
    return PatternElement(values, theta_range, phi_range, colormap, label, muted, hovered)
end

toggle_mute(elem::PatternElement) = PatternElement(elem; muted=(!elem.muted))
toggle_hover(elem::PatternElement) = PatternElement(elem; hovered=(!elem.hovered))

"""
A pattern occupies the whole shell whatever its data says, so the shared auto-scaling is told the
box rather than the numbers. What the shell spans is the plot's business — see `PatternState`.
"""
get_element_bounds(::PatternElement)::Tuple{Float32,Float32,Float32,Float32} =
    (-1.0f0, 1.0f0, -1.0f0, 1.0f0)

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
    pattern_data_range(elements) -> Union{Nothing,Tuple{Float32,Float32}}

The values the patterns actually cover between them, or `nothing` when none of them holds anything
finite.

What a plot *shows* of that is `PatternState`'s business; this is only the question "what is in the
data", which is what auto-scaling needs an answer to.
"""
function pattern_data_range(elements::Vector{<:AbstractPlotElement})::Union{Nothing,Tuple{Float32,Float32}}
    low = Inf32
    high = -Inf32
    for element in elements
        element isa PatternElement || continue
        element.muted && continue
        element_low, element_high = finite_extrema(vec(element.values))
        isnan(element_low) && continue
        low = min(low, element_low)
        high = max(high, element_high)
    end
    low <= high || return nothing
    return (low, high)
end

"""
    pattern_angular_extent(elements) -> (theta_range, phi_range)

The directions the patterns cover between them — the union of their own ranges, or the whole sphere
when there is nothing to ask.

This is what the graticule is drawn over, so a half-sphere pattern gets a half-sphere of shell
rather than a full one with nothing in the bottom of it.
"""
function pattern_angular_extent(elements::Vector{<:AbstractPlotElement})
    theta_low, theta_high = Inf32, -Inf32
    phi_low, phi_high = Inf32, -Inf32
    found = false

    for element in elements
        element isa PatternElement || continue
        element.muted && continue
        found = true
        theta_low = min(theta_low, minimum(element.theta_range))
        theta_high = max(theta_high, maximum(element.theta_range))
        phi_low = min(phi_low, minimum(element.phi_range))
        phi_high = max(phi_high, maximum(element.phi_range))
    end

    found || return ((0.0f0, Float32(π)), (0.0f0, 2.0f0 * Float32(π)))
    return ((theta_low, theta_high), (phi_low, phi_high))
end

"""
    pattern_range_overlap(a, b) -> Union{Nothing,Tuple{Float32,Float32}}

The part of `a` that is also in `b`, or `nothing` when they do not meet.
"""
function pattern_range_overlap(a::Tuple{Float32,Float32}, b::Tuple{Float32,Float32})
    low = max(min(a[1], a[2]), min(b[1], b[2]))
    high = min(max(a[1], a[2]), max(b[1], b[2]))
    low < high || return nothing
    return (low, high)
end
