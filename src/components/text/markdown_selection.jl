"""
One drawn row of a block: the characters `first_char + 1 … first_char + length(edges) - 1` of the
block's text, `edges` holding the x of each boundary between them (one more than the characters),
between `top` and `top + height`.
"""
struct MarkdownTextRow
    first_char::Int
    edges::Vector{Float32}
    top::Float32
    height::Float32
end

markdown_row_last_char(row::MarkdownTextRow)::Int = row.first_char + length(row.edges) - 1

"""The text a block's carets count in: a line's as drawn, a code block's code; an image has none."""
markdown_block_text(line::MarkdownLine)::String = line.text
markdown_block_text(block::MarkdownCodeBlock)::String = block.code
markdown_block_text(::MarkdownImageBlock)::String = ""
markdown_block_text(block::MarkdownMathBlock)::String = "\$\$" * block.latex * "\$\$"  # Copied as it was written

"""Push the right edge of each character of `text`, drawn from `x`; return where the text ends."""
function push_markdown_char_edges!(edges::Vector{Float32}, font, size_points::Real, text::AbstractString, x::Float32)::Float32
    for c in text
        x += measure_word_width_cached(font, string(c), size_points)
        push!(edges, x)
    end
    return x
end

"""Push the right edges of `count` characters sharing `width` from `x` evenly."""
function push_markdown_even_edges!(edges::Vector{Float32}, count::Int, x::Float32, width::Float32)
    for k in 1:count
        push!(edges, x + width * k / count)
    end
end

"""A line without `code` spans, cut into rows as `Text` wraps it."""
function markdown_text_rows(view::MarkdownView, line::MarkdownLine, x::Float32, y::Float32, width::Float32)::Vector{MarkdownTextRow}
    x_offset = _line_x_offset(line, view.style)
    x += x_offset
    width = max(0.0f0, width - x_offset)
    has_inline_code(line) && return markdown_inline_code_rows(view, line, x, y, width)

    font = get_font(line.style)
    size_points = line.style.size_points
    pieces = Tuple{Int,String}[]  # Each row's first character and text
    if view.wrap_text
        # `Text`'s wrap, word for word — including that an empty word (a doubled space) is dropped
        # where it would start a row.
        space_width = measure_word_width_cached(font, " ", size_points)
        current, current_first, current_width = "", 0, 0.0f0
        offset = 0
        for word in split(line.text, " ")
            word_width = measure_word_width_cached(font, word, size_points)
            if current == ""
                current, current_first, current_width = String(word), offset, word_width
            elseif current_width + space_width + word_width > width
                push!(pieces, (current_first, current))
                current, current_first, current_width = String(word), offset, word_width
            else
                current *= " " * word
                current_width += space_width + word_width
            end
            offset += length(word) + 1
        end
        push!(pieces, (current_first, current))
    else
        push!(pieces, (0, line.text))
    end

    rows = MarkdownTextRow[]
    for (k, (first_char, text)) in enumerate(pieces)
        row_x = x + calculate_horizontal_offset(width, measure_word_width_cached(font, text, size_points),
            view.horizontal_align)
        edges = Float32[row_x]
        push_markdown_char_edges!(edges, font, size_points, text, row_x)
        push!(rows, markdown_prose_row(first_char, edges, y, k, size_points))
    end
    return rows
end

"""
Row `k` of prose set at `size_points` from `y`: a line's pitch, from below the descenders of the
row above to below its own, as a selection is drawn over text.
"""
markdown_prose_row(first_char::Int, edges::Vector{Float32}, y::Float32, k::Int, size_points::Real)::MarkdownTextRow =
    MarkdownTextRow(first_char, edges, Float32(y + (k - 0.8f0) * size_points), Float32(size_points))

"""A line holding `code` spans, cut into rows as `draw_markdown_inline_code_line` draws it."""
function markdown_inline_code_rows(view::MarkdownView, line::MarkdownLine, x::Float32, y::Float32, width::Float32)::Vector{MarkdownTextRow}
    font = get_font(line.style)
    size_points = line.style.size_points
    code_style = markdown_inline_code_style(view, line)
    code_font = get_font(code_style)
    padding = markdown_inline_code_padding(code_style)
    space_width = measure_word_width_cached(font, " ", size_points)
    rows = MarkdownTextRow[]
    for (k, (words, line_width)) in enumerate(markdown_wrapped_lines(view, line, width))
        span_x = x + calculate_horizontal_offset(width, line_width, view.horizontal_align)
        edges = Float32[]
        first_char = next_char = isempty(rows) ? 0 : markdown_row_last_char(rows[end])
        for (j, word) in enumerate(words)
            j > 1 && (span_x += space_width)
            for span in word
                if isempty(edges)
                    first_char = next_char = span.offset
                    push!(edges, span_x)
                end
                # Characters no piece draws — the spaces between words — end where the next piece starts.
                while next_char < span.offset
                    push!(edges, span_x)
                    next_char += 1
                end
                span_width = markdown_span_width(line, code_style, span)
                if span.math
                    # A formula is not its source's characters side by side: they share its width.
                    push_markdown_even_edges!(edges, length(span.text), span_x, span_width)
                elseif span.code
                    push_markdown_char_edges!(edges, code_font, code_style.size_points, span.text, span_x + padding)
                    isempty(span.text) || (edges[end] = span_x + span_width)  # The pill's end
                else
                    push_markdown_char_edges!(edges, font, size_points, span.text, span_x)
                end
                next_char += length(span.text)
                span_x += span_width
            end
        end
        isempty(edges) && push!(edges, span_x)
        # A row's pitch, centred on its pill as the prose row is on its text.
        pitch = markdown_inline_code_pitch(line)
        top = markdown_inline_code_baseline(line, y, k) - 0.8f0 * size_points - (pitch - size_points) / 2
        push!(rows, MarkdownTextRow(first_char, edges, top, pitch))
    end
    return rows
end

"""A code block, a row per line of code."""
function markdown_text_rows(view::MarkdownView, block::MarkdownCodeBlock, x::Float32, y::Float32, ::Float32)::Vector{MarkdownTextRow}
    style = view.style.code_block
    font = get_font(style.text_style)
    size_points = style.text_style.size_points
    line_height = markdown_code_line_height(view.style)
    rows = MarkdownTextRow[]
    offset = 0
    for (k, code_line) in enumerate(split(block.code, '\n'))
        edges = Float32[x+style.padding]
        push_markdown_char_edges!(edges, font, size_points, code_line, x + style.padding)
        push!(rows, MarkdownTextRow(offset, edges, y + style.padding + (k - 1) * line_height, line_height))
        offset += length(code_line) + 1
    end
    return rows
end

"""A displayed formula: one row, its source's characters spread across the formula."""
function markdown_text_rows(view::MarkdownView, block::MarkdownMathBlock, x::Float32, y::Float32, width::Float32)::Vector{MarkdownTextRow}
    left, _ = markdown_display_formula_origin(view, block, x, y, width)
    edges = Float32[left]
    push_markdown_even_edges!(edges, length(markdown_block_text(block)), left, markdown_block_width(view, block))
    return [MarkdownTextRow(0, edges, y, markdown_block_height(view, block, width))]
end

"""An image: one row with nothing to select in it, so a selection passes over it as a line break."""
function markdown_text_rows(view::MarkdownView, block::MarkdownImageBlock, x::Float32, y::Float32, width::Float32)::Vector{MarkdownTextRow}
    return [MarkdownTextRow(0, Float32[x], y, markdown_block_height(view, block, width))]
end

"""Anchor and head in document order, or `nothing` when nothing is selected."""
function markdown_selection_range(selection::Union{Nothing,MarkdownSelection})::Union{Nothing,Tuple{MarkdownCaret,MarkdownCaret}}
    (selection === nothing || selection.anchor === nothing || selection.head === nothing) && return nothing
    selection.anchor == selection.head && return nothing
    return minmax(selection.anchor, selection.head)
end

"""
The characters of block `k` that are selected, as `(from, to)` caret positions, `to` one past the
block's end where the selection runs on beyond it. `nothing` where the block is not selected.
"""
function markdown_selected_chars(selection::Union{Nothing,MarkdownSelection}, k::Int, block::MarkdownBlock)::Union{Nothing,Tuple{Int,Int}}
    range = markdown_selection_range(selection)
    range === nothing && return nothing
    (from, to) = range
    (from.block <= k <= to.block) || return nothing
    count = length(markdown_block_text(block))
    first_char = k == from.block ? clamp(from.char, 0, count) : 0
    last_char = k == to.block ? clamp(to.char, 0, count) : count + 1
    return (first_char, last_char)
end

"""The highlight behind the selected characters of one block, row by row."""
function draw_markdown_selection(view::MarkdownView, block::MarkdownBlock, (from, to)::Tuple{Int,Int},
    x::Float32, y::Float32, width::Float32, projection_matrix::Mat4{Float32})
    for row in markdown_text_rows(view, block, x, y, width)
        row_end = markdown_row_last_char(row)
        low, high = max(from, row.first_char), min(to, row_end)
        low > high && continue
        left = row.edges[low-row.first_char+1]
        right = row.edges[high-row.first_char+1]
        # A selection running on past a row takes its line break with it, drawn as a sliver.
        to > row_end && (right += 0.3f0 * row.height)
        right > left || continue
        draw_rectangle(current_backend(), generate_rectangle_vertices(left, row.top, right - left, row.height),
            view.style.selection_color, projection_matrix)
    end
end

"""The caret nearest the point `(px, py)`; above the text the start, below it the end."""
function markdown_caret_at(view::MarkdownView, layout, x::Float32, width::Float32, px::Float32, py::Float32)::Union{Nothing,MarkdownCaret}
    isempty(layout) && return nothing
    py < layout[1][2] && return MarkdownCaret(1, 0)
    k = something(findfirst(((_, top, height),) -> py < top + height + view.style.line_spacing, layout), length(layout))
    (block, top, _) = layout[k]
    rows = markdown_text_rows(view, block, x, top, width)
    row = rows[something(findfirst(row -> py < row.top + row.height, rows), length(rows))]
    nearest = argmin(abs.(row.edges .- px))
    return MarkdownCaret(k, row.first_char + nearest - 1)
end

"""
A character as it reads: the mathematical bold and italic letters emphasis is drawn with are
copied as the plain letters they stand for.
"""
function markdown_plain_char(c::Char)::Char
    code = UInt32(c)
    code == 0x210E && return 'h'  # Mathematical italic small h
    if 0x1D400 <= code <= 0x1D49B  # Bold, italic and bold italic A–Z a–z
        letter = (code - 0x1D400) % 52
        return letter < 26 ? Char(UInt32('A') + letter) : Char(UInt32('a') + letter - 26)
    end
    0x1D7CE <= code <= 0x1D7D7 && return Char(UInt32('0') + code - 0x1D7CE)  # Bold digits
    return c
end

markdown_copied_text(::MarkdownBlock, text::String)::String = text
markdown_copied_text(::MarkdownLine, text::String)::String = map(markdown_plain_char, text)

"""The selected text, a line break between blocks."""
function markdown_selected_text(view::MarkdownView)::String
    range = markdown_selection_range(view.selection)
    range === nothing && return ""
    (from, to) = range
    blocks = parse_markdown_blocks(view)
    io = IOBuffer()
    for k in from.block:min(to.block, length(blocks))
        chars = collect(markdown_block_text(blocks[k]))
        first_char = k == from.block ? clamp(from.char, 0, length(chars)) : 0
        last_char = k == to.block ? clamp(to.char, 0, length(chars)) : length(chars)
        k > from.block && print(io, '\n')
        print(io, markdown_copied_text(blocks[k], String(chars[(first_char+1):max(first_char, last_char)])))
    end
    return String(take!(io))
end

"""The word around `caret` — letters, digits and `_` — from its start to its end."""
function markdown_word_at(view::MarkdownView, caret::MarkdownCaret)::Tuple{MarkdownCaret,MarkdownCaret}
    blocks = parse_markdown_blocks(view)
    chars = caret.block <= length(blocks) ? collect(markdown_block_text(blocks[caret.block])) : Char[]
    in_word(i) = 1 <= i <= length(chars) && (isletter(chars[i]) || isdigit(chars[i]) || chars[i] == '_')
    first_char = last_char = clamp(caret.char, 0, length(chars))
    while in_word(first_char)
        first_char -= 1
    end
    while in_word(last_char + 1)
        last_char += 1
    end
    return (MarkdownCaret(caret.block, first_char), MarkdownCaret(caret.block, last_char))
end

"""Everything: from the first block's start to the last one's end."""
function markdown_select_all(view::MarkdownView)::MarkdownSelection
    blocks = parse_markdown_blocks(view)
    isempty(blocks) && return view.selection
    return MarkdownSelection(view.selection; anchor=MarkdownCaret(1, 0),
        head=MarkdownCaret(length(blocks), length(markdown_block_text(blocks[end]))))
end

"""Copy and select-all, for a focused view. Nothing here edits, so nothing else is listened for."""
function handle_markdown_keys(view::MarkdownView, input::InputState)
    for key_event in input.key_events
        (Int(key_event.action) == Int(GLFW.PRESS) || Int(key_event.action) == Int(GLFW.REPEAT)) || continue
        (key_event.mods & (GLFW.MOD_CONTROL | GLFW.MOD_SUPER)) != 0 || continue
        if key_event.key == Int(GLFW.KEY_C)
            text = markdown_selected_text(view)
            isempty(text) || copy_to_clipboard(text)
        elseif key_event.key == Int(GLFW.KEY_A)
            view.on_selection_change(markdown_select_all(view))
        end
    end
end

function detect_click(view::MarkdownView, input::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    selection = view.selection
    selection === nothing && return nothing
    selection.is_focused && handle_markdown_keys(view, input)

    inside = inside_component(view, x, y, width, height, input.x, input.y)
    pressed_inside = input.drag_start_position[LeftButton] !== nothing &&
        inside_component(view, x, y, width, height, input.drag_start_position[LeftButton]...)
    z = Int32(parent_z + 1)
    caret() = markdown_caret_at(view, markdown_block_layout(view, y, width), x, width, input.x, input.y)

    # A drag begun here follows the pointer wherever it goes.
    if selection.is_focused && selection.anchor !== nothing && pressed_inside &&
        input.button_state[LeftButton] == IsPressed && input.is_dragging[LeftButton]
        head = caret()
        head === nothing && return nothing
        return ClickResult(z, () -> view.on_selection_change(MarkdownSelection(selection; head=head)))
    end

    if !inside
        # A press elsewhere lets go of the keyboard and of what was selected.
        if selection.is_focused && input.mouse_down[LeftButton]
            view.on_selection_change(MarkdownSelection())
        end
        return nothing
    end

    # A code block's copy button is pressed rather than selected through.
    for (block, top, _) in markdown_block_layout(view, y, width)
        block isa MarkdownCodeBlock || continue
        rect = markdown_copy_button_rect(view, x, top, width)
        hit_test(rect.x, rect.y, rect.width, rect.height, input.x, input.y) || continue
        request_pointer!(PointingHandPointer)
        input.mouse_down[LeftButton] || return nothing
        return ClickResult(z, () -> copy_markdown_code_block(block))
    end

    request_pointer!(IBeamPointer)
    if input.was_double_clicked[LeftButton]
        at = caret()
        at === nothing && return nothing
        (first_caret, last_caret) = markdown_word_at(view, at)
        return ClickResult(z, () -> view.on_selection_change(MarkdownSelection(first_caret, last_caret, true)))
    elseif input.mouse_down[LeftButton] && !input.is_dragging[LeftButton]
        at = caret()
        at === nothing && return nothing
        # Shift extends what is selected; a plain press starts again where it lands.
        extend = selection.anchor !== nothing && input.modifier_keys.shift
        new_selection = MarkdownSelection(extend ? selection.anchor : at, at, true)
        return ClickResult(z, () -> view.on_selection_change(new_selection))
    end
    return nothing
end
