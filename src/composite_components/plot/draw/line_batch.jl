"""
Struct for storing a batch of lines for efficient drawing.
"""
struct LineBatch
    points::Vector{Point2f}          # All line points
    colors::Vector{Vec4{Float32}}    # Color per point (for gradients)
    widths::Vector{Float32}          # Width per point (for variable thickness)
    line_patterns::Vector{Float32}   # Line pattern per point (enum as Float32). Int somehow doesn't work on all targets.
    line_progresses::Vector{Float32} # Cumulative distance along line for dash patterns
    line_caps::Vector{Float32}       # Line cap type per point (enum as Float32)
    segment_starts::Vector{Int32}    # Start indices for each line segment
    segment_lengths::Vector{Int32}   # Length of each line segment
end

function LineBatch()
    return LineBatch(
        Point2f[],
        Vec4{Float32}[],
        Float32[],
        Float32[],
        Float32[],
        Float32[],
        Int32[],
        Int32[]
    )
end

function empty_scratch!(batch::LineBatch)
    empty!(batch.points)
    empty!(batch.colors)
    empty!(batch.widths)
    empty!(batch.line_patterns)
    empty!(batch.line_progresses)
    empty!(batch.line_caps)
    empty!(batch.segment_starts)
    empty!(batch.segment_lengths)
    return batch
end

"""Line batches built for one draw (`ScratchPool`)."""
const LINE_BATCH_SCRATCH = ScratchPool{LineBatch}()

"""Point vectors built for one draw, such as a line plot's screen points (`ScratchPool`)."""
const POINT2F_SCRATCH = ScratchPool{Vector{Point2f}}()

"""
Add a complete line (series of connected points) to the batch. The dash progress is the distance
along the line, summed as the points are added (what `calculate_line_progress` gives).
"""
function add_line!(batch::LineBatch, points::Vector{Point2f}, color::Vec4{Float32}, width::Float32, line_pattern::LinePattern=SOLID, line_cap::LineCap=ROUND_CAP)
    if length(points) < 2
        return  # Need at least 2 points for a line
    end

    start_idx = length(batch.points) + 1
    append!(batch.points, points)

    # Enums as Float32 for the shader: Int somehow doesn't work on all targets.
    line_pattern_f32 = Float32(line_pattern)
    line_cap_f32 = Float32(line_cap)
    progress = 0.0f0
    for i in 1:length(points)
        i > 1 && (progress += norm(points[i] - points[i-1]))
        push!(batch.colors, color)
        push!(batch.widths, width)
        push!(batch.line_patterns, line_pattern_f32)
        push!(batch.line_progresses, progress)
        push!(batch.line_caps, line_cap_f32)
    end

    # Record this line segment
    push!(batch.segment_starts, Int32(start_idx))
    push!(batch.segment_lengths, Int32(length(points)))
end

"""
Add the line from `a` to `b` to the batch: `add_line!(batch, [a, b], …)` without the vector, for
grid lines, axes and ticks.
"""
function add_line!(batch::LineBatch, a::Point2f, b::Point2f, color::Vec4{Float32}, width::Float32, line_pattern::LinePattern=SOLID, line_cap::LineCap=ROUND_CAP)
    start_idx = length(batch.points) + 1
    push!(batch.points, a, b)
    push!(batch.colors, color, color)
    push!(batch.widths, width, width)
    line_pattern_f32 = Float32(line_pattern)
    push!(batch.line_patterns, line_pattern_f32, line_pattern_f32)
    push!(batch.line_progresses, 0.0f0, norm(b - a))
    line_cap_f32 = Float32(line_cap)
    push!(batch.line_caps, line_cap_f32, line_cap_f32)
    push!(batch.segment_starts, Int32(start_idx))
    push!(batch.segment_lengths, Int32(2))
    return nothing
end