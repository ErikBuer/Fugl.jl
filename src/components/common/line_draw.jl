"""
General-purpose line drawing functions for UI components like checkboxes.
Based on the plot line drawing functionality but simplified for common UI use.
"""

"""
Simple struct for storing lines to be drawn.
"""
struct SimpleLine
    points::Vector{Point2f}
    color::Vec4{Float32}
    width::Float32
    line_style::LinePattern
end

"""
    calculate_line_progress(points::Vector{Point2f})

Calculate cumulative distance along the line for pattern calculations.
"""
function calculate_line_progress(points::Vector{Point2f})
    if length(points) < 2
        return Float32[]
    end

    progress = Vector{Float32}(undef, length(points))
    progress[1] = 0.0f0

    for i in 2:length(points)
        segment_length = norm(points[i] - points[i-1])
        progress[i] = progress[i-1] + segment_length
    end

    return progress
end

"""
    push_line_quads!(vertices, shapes, points, color, width, line_style, anti_aliasing_width) -> Int

Append a UI line's segments to a flat batch's vectors (`flat_batch.jl`): one quad per segment,
`width` across, its texture coordinate the distance along the line and the side (-1 to 1), and one
shape texel for the whole line — width, pattern, anti-aliasing width. A segment of no length is
skipped, as the line shader collapsed it. Returns the number of quads. Pure CPU work, so the null
backend runs it too.
"""
function push_line_quads!(vertices::Vector{Float32}, shapes::Vector{Float32}, points::Vector{Point2f},
    color::Vec4{Float32}, width::Float32, line_style::LinePattern, anti_aliasing_width::Float32)::Int
    length(points) < 2 && return 0
    shape = length(shapes) ÷ 4
    push!(shapes, width, Float32(line_style), anti_aliasing_width, 0.0f0)
    half_width = width * 0.5f0
    progress = 0.0f0
    quads = 0
    for i in 1:(length(points)-1)
        start_point = points[i]
        direction = points[i+1] - start_point
        segment_length = norm(direction)
        next_progress = progress + segment_length
        if segment_length != 0.0f0
            unit = direction / segment_length
            perp = Point2f(-unit[2], unit[1]) * half_width
            end_point = start_point + direction
            push_flat_vertex!(vertices, start_point - perp, color, (progress, -1.0f0), QUAD_MODE_LINE, shape)
            push_flat_vertex!(vertices, end_point - perp, color, (next_progress, -1.0f0), QUAD_MODE_LINE, shape)
            push_flat_vertex!(vertices, end_point + perp, color, (next_progress, 1.0f0), QUAD_MODE_LINE, shape)
            push_flat_vertex!(vertices, start_point + perp, color, (progress, 1.0f0), QUAD_MODE_LINE, shape)
            quads += 1
        end
        progress = next_progress
    end
    return quads
end

"""
Vectors the null backend tessellates lines into and throws away, for compile coverage.
"""
const NULL_LINE_VERTICES = Float32[]
const NULL_LINE_SHAPES = Float32[]

function discard_line_quads!(f)
    empty!(NULL_LINE_VERTICES)
    empty!(NULL_LINE_SHAPES)
    f(NULL_LINE_VERTICES, NULL_LINE_SHAPES)
    return nothing
end

"""
    draw_line(points::Vector{Point2f}, color::Vec4{Float32}, width::Float32, line_style::LinePattern, projection_matrix::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)

Draw a single line with the specified properties.
"""
draw_line(
    points::Vector{Point2f},
    color::Vec4{Float32},
    width::Float32,
    line_style::LinePattern,
    projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0
) = draw_line(current_backend(), points, color, width, line_style, projection_matrix; anti_aliasing_width=anti_aliasing_width)

draw_line(
    ::RenderBackend, ::Vector{Point2f}, ::Vec4{Float32}, ::Float32, ::LinePattern, ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0
) = nothing

# The null backend still tessellates and throws the result away: line geometry generation is
# backend-independent CPU work, and running it here is what gets it compiled during precompilation.
function draw_line(
    ::NullBackend,
    points::Vector{Point2f},
    color::Vec4{Float32},
    width::Float32,
    line_style::LinePattern,
    ::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0
)
    discard_line_quads!((v, s) -> push_line_quads!(v, s, points, color, width, line_style, anti_aliasing_width))
    return nothing
end

function draw_line(
    ::GLBackend,
    points::Vector{Point2f},
    color::Vec4{Float32},
    width::Float32,
    line_style::LinePattern,
    projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0
)
    length(points) < 2 && return nothing
    batch = begin_flat_quads!(projection_matrix, UInt32(0))
    quads = push_line_quads!(batch.vertices, batch.shapes, points, color, width, line_style,
        resolve_anti_aliasing_width(anti_aliasing_width))
    end_flat_quads!(batch, quads)
    return nothing
end

draw_lines(::RenderBackend, ::Vector{SimpleLine}, ::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0) = nothing

# See the `NullBackend` method of `draw_line`: tessellate for compile coverage, discard the result.
function draw_lines(::NullBackend, lines::Vector{SimpleLine}, ::Mat4{Float32}; anti_aliasing_width::Float32=1.5f0)
    for line in lines
        discard_line_quads!((v, s) -> push_line_quads!(v, s, line.points, line.color, line.width, line.line_style,
            anti_aliasing_width))
    end
    return nothing
end

"""
Draw several lines, into the flat batch with everything else.
"""
function draw_lines(
    ::GLBackend,
    lines::Vector{SimpleLine},
    projection_matrix::Mat4{Float32};
    anti_aliasing_width::Float32=1.5f0
)
    isempty(lines) && return nothing
    batch = begin_flat_quads!(projection_matrix, UInt32(0))
    aa = resolve_anti_aliasing_width(anti_aliasing_width)
    quads = 0
    for line in lines
        quads += push_line_quads!(batch.vertices, batch.shapes, line.points, line.color, line.width, line.line_style, aa)
    end
    end_flat_quads!(batch, quads)
    return nothing
end

"""
    draw_simple_line(start_point::Point2f, end_point::Point2f, color::Vec4{Float32}, width::Float32, projection_matrix::Mat4{Float32}; line_style::LinePattern=SOLID, anti_aliasing_width::Float32=1.5f0)

Convenience function to draw a simple line between two points.
"""
function draw_simple_line(
    start_point::Point2f,
    end_point::Point2f,
    color::Vec4{Float32},
    width::Float32,
    projection_matrix::Mat4{Float32};
    line_style::LinePattern=SOLID,
    anti_aliasing_width::Float32=1.5f0
)
    points = [start_point, end_point]
    draw_line(current_backend(), points, color, width, line_style, projection_matrix; anti_aliasing_width=anti_aliasing_width)
end
