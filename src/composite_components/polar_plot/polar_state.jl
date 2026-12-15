"""
State management for polar plots.
"""
struct PolarState
    # Coordinate system configuration
    theta_start::Float32                    # Where θ=0 points (0 = right/east, π/2 = up/north, etc.)
    theta_direction::Symbol                 # :counterclockwise or :clockwise
    theta_range::Tuple{Float32,Float32}     # Angular range to display (e.g., (0, 2π) for full circle)

    # Radial range
    r_min::Float32                          # Minimum radius (often 0)
    r_max::Float32                          # Maximum radius
    auto_scale_r::Bool                      # Auto-calculate r_max from data

    # Grid configuration
    num_radial_circles::Int                 # Number of radial grid circles
    num_angular_lines::Int                  # Number of angular grid lines (spokes)

    # Angular label format
    angular_label_format::Symbol            # :degrees or :radians

    # Pan/drag state
    is_dragging::Bool                       # Whether a drag operation is in progress
    drag_start_radius::Union{Float32,Nothing}  # Radius at drag start position

    # Cache ID for render caching
    cache_id::UInt64
end

"""
Create PolarState with default values.
"""
function PolarState(;
    theta_start::Float32=0.0f0,                        # 0 radians = right/east
    theta_direction::Symbol=:counterclockwise,
    theta_range::Tuple{Float32,Float32}=(0.0f0, 2.0f0 * Float32(π)),  # Full circle
    r_min::Float32=0.0f0,
    r_max::Float32=1.0f0,
    auto_scale_r::Bool=true,
    num_radial_circles::Int=5,
    num_angular_lines::Int=12,                         # Every 30 degrees
    angular_label_format::Symbol=:degrees,
    is_dragging::Bool=false,
    drag_start_radius::Union{Float32,Nothing}=nothing,
    cache_id::UInt64=rand(UInt64)
)::PolarState
    return PolarState(
        theta_start,
        theta_direction,
        theta_range,
        r_min,
        r_max,
        auto_scale_r,
        num_radial_circles,
        num_angular_lines,
        angular_label_format,
        is_dragging,
        drag_start_radius,
        cache_id
    )
end

"""
Create a new PolarState with modified fields.
"""
function PolarState(base::PolarState;
    theta_start=base.theta_start,
    theta_direction=base.theta_direction,
    theta_range=base.theta_range,
    r_min=base.r_min,
    r_max=base.r_max,
    auto_scale_r=base.auto_scale_r,
    num_radial_circles=base.num_radial_circles,
    num_angular_lines=base.num_angular_lines,
    angular_label_format=base.angular_label_format,
    is_dragging=base.is_dragging,
    drag_start_radius=base.drag_start_radius,
    cache_id=base.cache_id
)::PolarState
    return PolarState(
        theta_start,
        theta_direction,
        theta_range,
        r_min,
        r_max,
        auto_scale_r,
        num_radial_circles,
        num_angular_lines,
        angular_label_format,
        is_dragging,
        drag_start_radius,
        cache_id
    )
end

"""
    reset_polar_view(state) -> PolarState

`state` with the radial range handed back to auto-scaling and any pan in progress forgotten — what a
double-click on a polar plot does. `r_min` is the caller's to restore: the plot does not know what it
was before the user moved it (`PolarPlot` itself only ever fits `r_max`).
"""
reset_polar_view(state::PolarState)::PolarState =
    PolarState(state; auto_scale_r=true, is_dragging=false, drag_start_radius=nothing)

"""
    polar_unit_point(r, theta, state) -> Point2f

Where `(r, theta)` lands on the unit disc of `state`'s view: the radius scaled so `r_min` is the
centre and `r_max` the rim, the angle turned by `theta_start` and `theta_direction`, y down as on
screen. Outside the angular range, or beyond `r_max`, it is NaN — a gap in a trace; below `r_min`
it is clamped to the centre. `center + radius * point` is then the screen position, which is what
lets a trace keep these points on the GPU and be resized by a uniform alone.
"""
@inline function polar_unit_point(r::Float32, theta::Float32, state::PolarState)::Point2f
    theta_normalized = mod2pi(theta)
    theta_min, theta_max = state.theta_range
    (theta_normalized < theta_min || theta_normalized > theta_max) && return Point2f(NaN32, NaN32)
    r > state.r_max && return Point2f(NaN32, NaN32)
    r_normalized = (max(r, state.r_min) - state.r_min) / (state.r_max - state.r_min)
    x, y = polar_to_cartesian(r_normalized, theta_normalized, state.theta_start, state.theta_direction)
    return Point2f(x, y)
end

"""
    polar_unit_points(r_data, theta_data, state) -> Vector{Point2f}

[`polar_unit_point`](@ref) for every sample of a trace.
"""
function polar_unit_points(r_data::Vector{Float32}, theta_data::Vector{Float32}, state::PolarState)::Vector{Point2f}
    points = Vector{Point2f}(undef, length(r_data))
    @inbounds for i in eachindex(r_data, theta_data)
        points[i] = polar_unit_point(r_data[i], theta_data[i], state)
    end
    return points
end

"""
What a trace's unit-disc points depend on besides its data: the radial limits and the angular
settings. Not the circle's size or place, which is the transform's.
"""
polar_view_key(state::PolarState) =
    (state.r_min, state.r_max, state.theta_range, state.theta_start, state.theta_direction)

"""
A trace's unit-disc points by key, kept on the CPU for the hover test, which measures the cursor
against them rather than mapping every sample again on every mouse move; the drawing path uploads
from the same entry. The last `POLAR_UNIT_POINT_CAPACITY` sets are kept, least recently used
dropped first. Render thread only.
"""
const POLAR_UNIT_POINT_CACHE = Dict{UInt,Vector{Point2f}}()
const POLAR_UNIT_POINT_ORDER = UInt[]
const POLAR_UNIT_POINT_CAPACITY = 8

"""
    polar_trace_points(r_data, theta_data, state) -> (key, points)

A trace's unit-disc points under `state`'s view, from the cache when they are there, and the key
they are cached (and kept on the GPU) under.
"""
function polar_trace_points(r_data::Vector{Float32}, theta_data::Vector{Float32},
    state::PolarState)::Tuple{UInt,Vector{Point2f}}
    key = hash((polyline_data_hash(theta_data, r_data), :polar_trace, polar_view_key(state)))
    points = get(POLAR_UNIT_POINT_CACHE, key, nothing)
    order = POLAR_UNIT_POINT_ORDER
    if points === nothing
        points = polar_unit_points(r_data, theta_data, state)
        POLAR_UNIT_POINT_CACHE[key] = points
        push!(order, key)
        if length(order) > POLAR_UNIT_POINT_CAPACITY
            delete!(POLAR_UNIT_POINT_CACHE, popfirst!(order))
        end
    elseif last(order) != key
        deleteat!(order, findfirst(==(key), order))
        push!(order, key)
    end
    return key, points
end

"""Forget every cached set of unit-disc points."""
function clear_polar_point_cache!()
    empty!(POLAR_UNIT_POINT_CACHE)
    empty!(POLAR_UNIT_POINT_ORDER)
    return nothing
end
