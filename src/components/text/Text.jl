include("stub_font.jl")
include("font_cache.jl")
include("text_raster.jl")
include("utilities.jl")
include("text_style.jl")
include("glyph_atlas.jl")
include("glyph_batch.jl")
include("draw.jl")

struct TextView <: AbstractView
    text::String
    style::TextStyle
    horizontal_align::Symbol  # :left, :center, :right
    vertical_align::Symbol    # :top, :middle, :bottom
    wrap_text::Bool           # Whether to wrap text to new lines or clip
end

"""
    TextLabel(text::String; style=TextStyle(), horizontal_align=:center, vertical_align=:middle, wrap_text=true)

A piece of text: `text` in `style`, aligned in the area it is given, wrapped at spaces to its
width (or clipped, with `wrap_text=false`).

`Fugl.Text` is the same function under its old name. It is not exported, because Base exports a
`Text` too and `using Fugl` would leave the name undefined; `using Fugl: Text` still works.
"""
function TextLabel(text::String; style=TextStyle(), horizontal_align=:center, vertical_align=:middle, wrap_text=true)
    return TextView(text, style, horizontal_align, vertical_align, wrap_text)
end

# The old name, kept for code that imports it (`using Fugl: Text`). Not exported: see above.
const Text = TextLabel

"""
    measure(view::TextView)::Tuple{Float32,Float32}

Assumes text is rendered in a single line.
"""
function measure(view::TextView)::Tuple{Float32,Float32}
    font = get_font(view.style)
    size_points = view.style.size_points

    # Original behavior - measure as single line (will wrap based on container width)
    # text_width = measure_word_width(font, view.text, size_points)
    text_width = measure_word_width_cached(font, view.text, size_points)
    text_height = Float32(size_points) * 1.3f0 + 2.0f0
    text_width = text_width + 2.0

    return (text_width, text_height)
end

"""
Measure the width of the text when constrained by available height.
"""
function measure_width(view::TextView, available_height::Float32)::Float32
    # Text width is not constrained by height, so return the full measured width

    font = get_font(view.style)
    size_points = view.style.size_points

    # Original behavior - measure as single line (will wrap based on container width)
    text_width = measure_word_width_cached(font, view.text, size_points)
    text_width = text_width + 2.0

    return text_width
end

"""
Lines of text laid out for one draw (`ScratchPool`).
"""
const TEXT_LINE_SCRATCH = ScratchPool{Vector{SubString{String}}}()

"""
    wrap_text_lines!(lines, font, text, size_points, width) -> lines

`text` broken at single spaces into lines no wider than `width`, appended to `lines`. Each line is
a `SubString` of `text`: the spaces between its words are kept as written, the one a line breaks at
is dropped, and a word wider than the line gets a line to itself (clipped where it is drawn). An
empty word (two spaces) is as wide as nothing, and a line that has only empty words so far starts
over at the next word — the rule the old `split`-and-concatenate code followed, kept so that
layouts don't move.
"""
function wrap_text_lines!(lines::Vector{SubString{String}}, font::FontHandle, text::String,
    size_points::Real, width::Float32)::Vector{SubString{String}}
    space_width = measure_word_width_cached(font, " ", size_points)
    line_start, line_last = 1, 0  # empty while line_last < line_start
    line_width = 0.0f0
    word_start = 1
    while true
        space = findnext(==(' '), text, word_start)
        word_last = space === nothing ? lastindex(text) : prevind(text, space)
        word_width = measure_word_width_cached(font, SubString(text, word_start, word_last), size_points)
        if line_last < line_start
            line_start, line_last, line_width = word_start, word_last, word_width
        elseif line_width + space_width + word_width > width
            push!(lines, SubString(text, line_start, line_last))
            line_start, line_last, line_width = word_start, word_last, word_width
        else
            line_last = word_last < word_start ? prevind(text, word_start) : word_last
            line_width += space_width + word_width
        end
        space === nothing && break
        word_start = space + 1
    end
    push!(lines, SubString(text, line_start, line_last))
    return lines
end

function measure_height(view::TextView, available_width::Float32)::Float32
    font = get_font(view.style)
    size_points = view.style.size_points
    line_height = Float32(size_points)

    # Non-wrapping text is always a single line
    if !view.wrap_text
        return line_height * 1.3f0 + 2.0f0
    end

    lines = wrap_text_lines!(take_scratch!(TEXT_LINE_SCRATCH), font, view.text, size_points, available_width)
    line_count = length(lines)
    give_back_scratch!(TEXT_LINE_SCRATCH, lines)

    return line_count * line_height + line_height * 0.3f0 + 2.0f0
end

function apply_layout(view::TextView, x::Float32, y::Float32, width::Float32, height::Float32)
    # Text layout is simple: it occupies the entire area provided
    return (x, y, width, height)
end

function interpret_view(view::TextView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix_points::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Extract style properties
    font = get_font(view.style)
    size_points = view.style.size_points
    color = view.style.color

    # Lines as they are drawn: the whole text clipped, or wrapped to the width.
    lines = take_scratch!(TEXT_LINE_SCRATCH)
    if view.wrap_text
        wrap_text_lines!(lines, font, view.text, size_points, width)
    else
        push!(lines, SubString(view.text))
    end

    # Calculate total text height (include descender space: ~30% of em below baseline)
    line_height = Float32(size_points)
    total_height = length(lines) * line_height + line_height * 0.3f0

    # Calculate vertical alignment offset with proper multi-line support
    vertical_offset = calculate_text_vertical_offset(height, total_height, line_height, view.vertical_align)

    # Collect positions for all lines for batched rendering
    x_positions = take_scratch!(FLOAT32_SCRATCH)
    y_positions = take_scratch!(FLOAT32_SCRATCH)

    # Start from the top of the text block (y + vertical_offset gives us the baseline of the first line)
    current_y = y + vertical_offset
    for line in lines
        # Calculate horizontal alignment offset
        line_width = measure_word_width_cached(font, line, size_points)
        horizontal_offset = calculate_horizontal_offset(width, line_width, view.horizontal_align)

        # Snap positions to pixel boundaries for crisp text rendering (a no-op under a
        # continuous mode, where line origins must track the zoom smoothly)
        push!(x_positions, snap_text_position(Float32(x + horizontal_offset)))
        push!(y_positions, snap_text_position(Float32(current_y)))

        # Move to the next line using consistent line height
        current_y += line_height
    end

    # Render all lines in a single batched call for maximum performance.
    # Pass the component bounds so glyphs that are not fully inside are culled.
    draw_multiline_text_batched(
        font,                     # Font face
        lines,                    # All lines of text
        x_positions,              # X positions for each line
        y_positions,              # Y positions for each line
        size_points,              # Text size
        projection_matrix_points, # Projection matrix
        color;                    # Text color
        clip_bounds_points=Rectangle(x, y, width, height)
    )
    give_back_scratch!(FLOAT32_SCRATCH, y_positions)
    give_back_scratch!(FLOAT32_SCRATCH, x_positions)
    give_back_scratch!(TEXT_LINE_SCRATCH, lines)
    return nothing
end

"""
Text prefers its intrinsic width based on content.
"""
function preferred_width(::TextView)::Bool
    return true
end

"""
Text prefers its intrinsic height based on font size and line count.
"""
function preferred_height(::TextView)::Bool
    return true
end