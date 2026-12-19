"""
Points per horizontal pixel above which a trace is decimated before upload.

Above 1 point per pixel the extra points are already invisible; the margin here keeps short
traces and mild oversampling on the exact path, where they cost nothing anyway.
"""
const POLYLINE_DECIMATION_THRESHOLD = Ref{Float32}(4.0f0)

"""
    x_is_non_decreasing(x_data) -> Bool

Whether `x_data` is sorted, ignoring NaN gap markers.

Min/max bucketing assumes each bucket is a contiguous run of the trace, which only holds when x
advances monotonically — true for sweeps and time series, false for parametric traces (a Nyquist
or hysteresis curve drawn on Cartesian axes). Decimating one of those would reorder it into
nonsense, so the check gates the whole path.
"""
function x_is_non_decreasing(x_data::Vector{Float32})::Bool
    # Every frame for every dense trace, so first a pass the compiler can vectorize, which settles
    # nearly every trace: neighbours out of order mean unsorted, NaN or not; no neighbours out of
    # order and no NaN means sorted. Eight times faster than the exact loop on a million points.
    n = length(x_data)
    n < 2 && return true
    descent = false
    gap = false
    @inbounds @simd for i in 1:(n-1)
        a = x_data[i]
        b = x_data[i+1]
        descent |= b < a
        gap |= a != a
    end
    descent && return false
    gap || return true
    # A NaN sits between values that must still be compared across it: 1, NaN, 0 is unsorted.
    previous = -Inf32
    @inbounds for value in x_data
        isnan(value) && continue
        value < previous && return false
        previous = value
    end
    return true
end

"""
    decimate_minmax(x_data, y_data, x_min, x_max, bucket_count) -> Vector{Point2f}

Reduce a trace to at most two points per bucket: the minimum and the maximum y in that bucket,
emitted in their original order so the polyline still runs left to right.

Buckets span `[x_min, x_max]`, which is the *visible* x-range rather than the data's own range —
points outside it collapse into the two edge buckets instead of consuming interior columns, so
zooming in spends the full pixel budget on what is actually on screen.

NaN gap markers are preserved: a bucket containing one emits a NaN point, so a gap in the source
stays a gap on screen rather than being bridged by a spurious segment.
"""
function decimate_minmax(
    x_data::Vector{Float32},
    y_data::Vector{Float32},
    x_min::Float32,
    x_max::Float32,
    bucket_count::Int
)::Vector{Point2f}
    n = length(x_data)
    points = Point2f[]
    (n == 0 || bucket_count < 1) && return points
    sizehint!(points, 2 * bucket_count + 2)

    span = x_max - x_min
    span <= 0.0f0 && return points
    scale = Float32(bucket_count) / span

    current_bucket = -1
    min_index = 0
    max_index = 0
    # The running extremes are carried as values, not re-read through their indices. Reloading
    # `y_data[min_index]` every iteration is a dependent memory access in the innermost loop of
    # the whole draw path; keeping them in registers is what lets it vectorise.
    min_value = 0.0f0
    max_value = 0.0f0
    saw_gap = false

    @inbounds for i in 1:n
        x_value = x_data[i]
        y_value = y_data[i]

        # Clamping rather than skipping keeps off-screen data attached to the visible trace, so
        # the line still enters and leaves the plot area through the correct edge.
        bucket = if isnan(x_value)
            current_bucket
        else
            clamp(floor(Int, (x_value - x_min) * scale), 0, bucket_count - 1)
        end

        if bucket != current_bucket
            current_bucket >= 0 && flush_minmax_bucket!(points, x_data, y_data, min_index, max_index, saw_gap)
            current_bucket = bucket
            min_index = 0
            max_index = 0
            saw_gap = false
        end

        if isnan(x_value) || isnan(y_value)
            saw_gap = true
            continue
        end

        if min_index == 0
            min_index = i
            max_index = i
            min_value = y_value
            max_value = y_value
        else
            if y_value < min_value
                min_value = y_value
                min_index = i
            end
            if y_value > max_value
                max_value = y_value
                max_index = i
            end
        end
    end
    current_bucket >= 0 && flush_minmax_bucket!(points, x_data, y_data, min_index, max_index, saw_gap)

    return points
end

"""
Emit one finished bucket: its extremes in the order they occurred, then a gap marker if a NaN
fell in it.

A top-level function rather than a closure inside [`decimate_minmax`](@ref) on purpose. Closing
over the loop's mutable accumulators would box every one of them, turning the innermost
comparisons of the decimation loop into pointer chases through heap cells — measurably the
dominant cost of the whole draw path when it was written that way.

One marker per bucket is an approximation: a bucket collapses to two points, so a gap inside it
can only be placed at one end. Trailing is the right end — a NaN run ends the samples before it
and the next bucket resumes the trace, which is what a gap means.
"""
@inline function flush_minmax_bucket!(
    points::Vector{Point2f},
    x_data::Vector{Float32},
    y_data::Vector{Float32},
    min_index::Int,
    max_index::Int,
    saw_gap::Bool
)
    @inbounds if min_index != 0
        first_index, second_index = minmax(min_index, max_index)
        push!(points, Point2f(x_data[first_index], y_data[first_index]))
        if second_index != first_index
            push!(points, Point2f(x_data[second_index], y_data[second_index]))
        end
    end
    saw_gap && push!(points, Point2f(NaN32, NaN32))
    return nothing
end

"""
    interleave_points(x_data, y_data) -> Vector{Point2f}

Pack separate coordinate arrays into the interleaved vec2 layout the vertex buffer expects.
Runs only on a cache miss.
"""
function interleave_points(x_data::Vector{Float32}, y_data::Vector{Float32})::Vector{Point2f}
    n = min(length(x_data), length(y_data))
    points = Vector{Point2f}(undef, n)
    @inbounds for i in 1:n
        points[i] = Point2f(x_data[i], y_data[i])
    end
    return points
end


"""
    polyline_progress_interleaved(points, scale) -> Vector{Float32}

Pack `points` as `(x, y, arc_length)` triples, where `arc_length` is the cumulative distance
along the polyline **in screen units** under a transform whose scale is `scale`.

Dash phase has to be measured in screen space — a dash is a fixed number of pixels, not a fixed
number of volts — and a plot's transform is anisotropic: `scale_x` and `scale_y` move
independently as the view changes. That rules out the approach three.js and deck.gl use, where
arc length is precomputed once in world space and shipped as a static attribute; under an
anisotropic transform the world-space length of a segment is not proportional to its screen
length, and the dashes come out visibly uneven along a curve.

What makes precomputation work anyway is that the scale only changes when the view *zooms*.
Panning is pure translation, so a buffer keyed on `(data, scale)` survives every pan untouched,
and only a zoom pays this linear pass. See `polyline_points_for` for the keying.

Arc length restarts at zero after every gap, so each visible run begins on a fresh dash rather
than inheriting the phase of a run it is not connected to. That matches the batched path, which
splits at NaN into separate lines each starting from zero.
"""
function polyline_progress_interleaved(points::Vector{Point2f}, scale::Point2f)::Vector{Float32}
    n = length(points)
    out = Vector{Float32}(undef, 3 * n)
    n == 0 && return out

    scale_x = scale[1]
    scale_y = scale[2]
    progress = 0.0f0

    @inbounds for i in 1:n
        point = points[i]
        x = point[1]
        y = point[2]

        if i > 1
            previous = points[i-1]
            dx = (x - previous[1]) * scale_x
            dy = (y - previous[2]) * scale_y
            step = sqrt(dx * dx + dy * dy)
            # A gap makes `step` NaN. Restarting rather than propagating keeps the NaN out of
            # every later entry, which would otherwise disable the pattern for the whole rest of
            # the trace.
            progress = isfinite(step) ? progress + step : 0.0f0
        end

        out[3i-2] = x
        out[3i-1] = y
        out[3i] = progress
    end

    return out
end


"""
    stem_segments(x_data, y_data, baseline) -> Vector{Point2f}

Build a stem plot's vertical lines as independent 2-point segments: `(x, baseline)` then
`(x, y)` for each sample worth drawing.

Deliberately a pure function of the data and the baseline, with no reference to the view. The
CPU-side version this replaces clamped the baseline into the visible y range and dropped stems
whose x fell outside it, which made the geometry change on every pan and zoom — it had to,
because without a scissor an off-screen baseline would have drawn a stem straight through the
axis labels. With the plot area scissored, the honest geometry can go to the GPU once and be
clipped there, so panning and zooming a stem plot now touch no vertex data at all.

Samples sitting on the baseline are skipped: a zero-length stem has no direction, so it would
contribute a degenerate quad and nothing visible.
"""
function stem_segments(x_data::Vector{Float32}, y_data::Vector{Float32}, baseline::Float32)::Vector{Point2f}
    n = min(length(x_data), length(y_data))
    points = Point2f[]
    sizehint!(points, 2 * n)

    @inbounds for i in 1:n
        x = x_data[i]
        y = y_data[i]
        # A NaN sample has no stem to draw. Skipping it here keeps the buffer free of the
        # degenerate instances a gap marker would add — unlike a trace, independent segments
        # need no separator to stay independent.
        (isnan(x) || isnan(y)) && continue
        abs(baseline - y) <= 1.0f-6 && continue
        push!(points, Point2f(x, baseline))
        push!(points, Point2f(x, y))
    end

    return points
end
