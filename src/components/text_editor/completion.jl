abstract type CompletionSource end

"""
One entry of the menu: `label` is what is shown as typed (`\\gamma`), `replacement` what takes the
place of the word when it is chosen (`γ`), and is shown in front of the label. An entry with
`on_accept` does that instead of replacing anything (a spelling's "Add to dictionary").
"""
struct CompletionItem
    label::String
    replacement::String
    on_accept::Union{Nothing,VoidCallback}
end

CompletionItem(label::AbstractString, replacement::AbstractString; on_accept::F=nothing) where {F} =  # `F`: an argument only passed on is compiled for `Function` otherwise
    CompletionItem(String(label), String(replacement),
        on_accept === nothing ? nothing : wrap_callback(VoidCallback, on_accept))

"""
The menu as it stands: the characters of the caret's line the chosen entry replaces (`columns`,
1-based), what is offered, and which is chosen.
"""
struct CompletionMenu
    columns::UnitRange{Int}
    items::Vector{CompletionItem}
    selected::Int
end

"""
    completion_candidates(source, line, column) -> Union{Nothing, Tuple{UnitRange{Int}, Vector{CompletionItem}}}

The word at `column` (1-based, the caret's) on `line` that `source` would replace — as the
characters it spans — and what it offers for it, best first; `nothing` when it has nothing to say.
"""
completion_candidates(::Nothing, ::AbstractString, ::Int) = nothing

"""What a source answers: the characters its entry replaces and the entries, or `nothing`."""
const CompletionCandidates = Union{Nothing,Tuple{UnitRange{Int},Vector{CompletionItem}}}

"""
    AnyCompletionSource(source)

A completion source of any type, asked through a `Callback` compiled for its own type when it is
wrapped — as `AnyView` holds a view — so an editor holding one asks it by a static call, which
`juliac --trim` needs. Editors wrap what they are given; a source defines `completion_candidates`
and nothing else.
"""
struct AnyCompletionSource <: CompletionSource
    source::Any
    candidates::Callback{CompletionCandidates,Tuple{String,Int}}
end

AnyCompletionSource(source::AnyCompletionSource) = source
AnyCompletionSource(source::S) where {S<:CompletionSource} = AnyCompletionSource(source,
    Callback{CompletionCandidates,Tuple{String,Int}}((line, column) -> completion_candidates(source, line, column)))

Base.convert(::Type{AnyCompletionSource}, source::CompletionSource) = AnyCompletionSource(source)
Base.convert(::Type{AnyCompletionSource}, source::AnyCompletionSource) = source

completion_candidates(source::AnyCompletionSource, line::AbstractString, column::Int) =
    source.candidates(String(line), column)

"""
Several sources behind one menu: the first that has something to say for the caret's word is asked.
"""
struct CompletionSources <: CompletionSource
    sources::Vector{AnyCompletionSource}
end

function completion_candidates(chain::CompletionSources, line::AbstractString, column::Int)
    for source in chain.sources
        found = completion_candidates(source, line, column)
        found === nothing || return found
    end
    return nothing
end

"""
    completion_menu(state, source) -> Union{Nothing, CompletionMenu}

The menu `source` opens for `state`'s caret: none while text is selected, after Escape, or when
nothing is offered.
"""
function completion_menu(state::EditorState, source)::Union{Nothing,CompletionMenu}
    source === nothing && return nothing
    state.completion.dismissed && return nothing
    has_selection(state) && return nothing
    lines = get_lines(state)
    1 <= state.cursor.line <= length(lines) || return nothing
    found = completion_candidates(source, lines[state.cursor.line], state.cursor.column)
    found === nothing && return nothing
    columns, items = found
    isempty(items) && return nothing
    return CompletionMenu(columns, items, clamp(state.completion.selected, 1, length(items)))
end

"""
`state` with the word the menu was opened for replaced by its chosen entry, as one edit — or, for an
entry with its own `on_accept`, that done and the text left as it is.
"""
function accept_completion(state::EditorState, menu::CompletionMenu)::EditorState
    item = menu.items[menu.selected]
    if item.on_accept !== nothing
        item.on_accept()
        return EditorState(state; completion=CompletionChoice())
    end
    line = state.cursor.line
    word = EditorState(state; selection_start=CursorPosition(line, first(menu.columns)),
        selection_end=CursorPosition(line, last(menu.columns) + 1))
    return apply_editor_action(word, InsertText(item.replacement))
end

"""
    completion_key(state, source, event) -> Union{Nothing, EditorState}

What a key does to an open menu: Up and Down choose (wrapping round), Tab takes the chosen entry,
Escape puts the menu away. `nothing` when no menu is open or the key is not one of these, and the
key goes to the text as usual — so a space, say, is typed and the word left as it is.
"""
function completion_key(state::EditorState, source, event::KeyEvent)::Union{Nothing,EditorState}
    Int(event.action) == Int(GLFW.PRESS) || Int(event.action) == Int(GLFW.REPEAT) || return nothing
    (event.mods & (GLFW.MOD_CONTROL | GLFW.MOD_SUPER | GLFW.MOD_ALT)) == 0 || return nothing
    menu = completion_menu(state, source)
    menu === nothing && return nothing
    count = length(menu.items)
    if event.key == Int(GLFW.KEY_UP)
        return EditorState(state; completion=CompletionChoice(mod1(menu.selected - 1, count), false, state.completion.pointer))
    elseif event.key == Int(GLFW.KEY_DOWN)
        return EditorState(state; completion=CompletionChoice(mod1(menu.selected + 1, count), false, state.completion.pointer))
    elseif event.key == Int(GLFW.KEY_TAB)
        return accept_completion(state, menu)
    elseif event.key == Int(GLFW.KEY_ESCAPE)
        return EditorState(state; completion=CompletionChoice(menu.selected, true, state.completion.pointer))
    end
    return nothing
end

# ── LaTeX names ──────────────────────────────────────────────────────────────

"""
LaTeX names → characters: `\\gamma` → γ, `\\Gamma` → Γ, `\\int` → ∫, `\\_1` → ₁, `\\^2` → ², `\\bfA` → 𝐀.
The table is Julia's own (the REPL's tab completion), read from the standard library when Fugl is
compiled, so the names are the ones a Julia user already types.
"""
struct LatexCompletion <: CompletionSource end

module LatexSymbolTable
include(joinpath(Sys.STDLIB, "REPL", "src", "latex_symbols.jl"))
end

"""Every LaTeX name as a completion, sorted by name, so a prefix is a range (`searchsorted`)."""
const LATEX_COMPLETIONS = sort!([CompletionItem(name, symbol) for (name, symbol) in LatexSymbolTable.latex_symbols];
    by=item -> item.label)

"""Characters typed after `\\` before anything is offered."""
const LATEX_COMPLETION_MIN_LETTERS = 1

"""At most this many entries are offered: a single letter after `\\` matches hundreds."""
const LATEX_COMPLETION_LIMIT = 200

"""
The names starting with `prefix`, the shortest first (so `\\in` comes before `\\infty`, and a name
typed out in full is first), then by name.
"""
function latex_completions(prefix::AbstractString)::Vector{CompletionItem}
    first_index = searchsortedfirst(LATEX_COMPLETIONS, CompletionItem(prefix, ""); by=item -> item.label)
    matches = CompletionItem[]
    for index in first_index:length(LATEX_COMPLETIONS)
        item = LATEX_COMPLETIONS[index]
        startswith(item.label, prefix) || break
        push!(matches, item)
    end
    sort!(matches; by=item -> (length(item.label), item.label))
    length(matches) > LATEX_COMPLETION_LIMIT && resize!(matches, LATEX_COMPLETION_LIMIT)
    return matches
end

"""
The word is from the last `\\` before the caret, with no space in it, and at least
`LATEX_COMPLETION_MIN_LETTERS` characters after the backslash — fewer match too much to be worth a menu.
"""
function completion_candidates(::LatexCompletion, line::AbstractString, column::Int)
    characters = collect(line)
    before = characters[1:min(column-1, length(characters))]
    backslash = findlast(==('\\'), before)
    backslash === nothing && return nothing
    word = String(before[backslash:end])
    length(word) > LATEX_COMPLETION_MIN_LETTERS || return nothing
    any(isspace, word) && return nothing
    matches = latex_completions(word)
    isempty(matches) && return nothing
    return (backslash:(column-1), matches)
end

# ── The menu on screen ───────────────────────────────────────────────────────

"""
How a completion menu looks: entries in `text_style`, each replacement in its colour and the name
after it in `label_color`, the chosen entry on `selected_color`.
"""
struct CompletionMenuStyle
    text_style::TextStyle
    label_color::Vec4{Float32}
    background_color::Vec4{Float32}
    selected_color::Vec4{Float32}
    border_color::Vec4{Float32}
    border_width::Float32
    corner_radius::Float32
    padding::Float32
    max_visible_items::Int
end

function CompletionMenuStyle(;
    text_style=TextStyle(),
    label_color=Vec4{Float32}(0.4f0, 0.4f0, 0.4f0, 1.0f0),
    background_color=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    selected_color=Vec4{Float32}(0.85f0, 0.9f0, 1.0f0, 1.0f0),
    border_color=Vec4{Float32}(0.5f0, 0.5f0, 0.5f0, 1.0f0),
    border_width=1.0f0,
    corner_radius=4.0f0,
    padding=6.0f0,
    max_visible_items=8
)
    return CompletionMenuStyle(text_style, label_color, background_color, selected_color, border_color,
        Float32(border_width), Float32(corner_radius), Float32(padding), max_visible_items)
end

"""The entries shown: at most `max_visible_items`, scrolled just far enough to show the chosen one."""
function completion_visible_range(menu::CompletionMenu, style::CompletionMenuStyle)::UnitRange{Int}
    shown = min(length(menu.items), style.max_visible_items)
    first_index = clamp(menu.selected - shown + 1, 1, length(menu.items) - shown + 1)
    return first_index:(first_index+shown-1)
end

"""
Where a menu's parts lie with its top-left corner at (`x`, `y`) [points]: its size, each row's height,
the rows shown and the width of the replacement column. Drawing and pressing both read it, so a press
lands on the row drawn under it.
"""
struct CompletionMenuLayout
    x::Float32
    y::Float32
    width::Float32
    height::Float32
    row_height::Float32
    replacement_width::Float32
    rows::UnitRange{Int}
end

function completion_menu_layout(menu::CompletionMenu, style::CompletionMenuStyle, x::Float32, y::Float32)::CompletionMenuLayout
    font = get_font(style.text_style)
    size_points = style.text_style.size_points
    row_height = Float32(size_points * 1.5f0)
    rows = completion_visible_range(menu, style)
    replacement_width = maximum(measure_word_width_cached(font, menu.items[i].replacement, size_points) for i in rows)
    label_width = maximum(measure_word_width_cached(font, menu.items[i].label, size_points) for i in rows)
    width = 2 * style.padding + replacement_width + size_points + label_width
    height = length(rows) * row_height + 2 * style.border_width
    return CompletionMenuLayout(x, y, Float32(width), Float32(height), row_height, Float32(replacement_width), rows)
end

"""The entry whose row is under `point`, or `nothing` off the menu (a press on its border is the nearest row's)."""
function completion_menu_row_at(layout::CompletionMenuLayout, style::CompletionMenuStyle, point::Point2f)::Union{Nothing,Int}
    layout.x <= point[1] <= layout.x + layout.width && layout.y <= point[2] <= layout.y + layout.height || return nothing
    row = Int(floor((point[2] - layout.y - style.border_width) / layout.row_height))
    return clamp(first(layout.rows) + row, first(layout.rows), last(layout.rows))
end

"""
    draw_completion_menu(menu, style, x, y, projection_matrix)

The menu with its top-left corner at (`x`, `y`) [points] — under the start of the word it completes.
"""
function draw_completion_menu(menu::CompletionMenu, style::CompletionMenuStyle, x::Float32, y::Float32,
    projection_matrix::Mat4{Float32})
    layout = completion_menu_layout(menu, style, x, y)
    font = get_font(style.text_style)
    size_points = style.text_style.size_points
    width, height = layout.width, layout.height
    outer_radius = style.corner_radius + style.border_width
    clear = Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.0f0)

    # The fill, then the chosen row, then the border over both: the row runs out to the menu's outer edge
    # with its rounding, and the border's inner edge is where it is seen to end — one edge, not two drawn
    # to meet, which left a seam of the fill between them.
    draw_rounded_rectangle(current_backend(), generate_rectangle_vertices(x, y, width, height), width, height,
        style.background_color, clear, 0.0f0, outer_radius, projection_matrix, 1.5f0)
    for (row, index) in enumerate(layout.rows)
        item = menu.items[index]
        row_top = y + style.border_width + (row - 1) * layout.row_height
        if index == menu.selected
            is_first, is_last = row == 1, row == length(layout.rows)
            top = is_first ? y : row_top
            bottom = is_last ? y + height : row_top + layout.row_height
            top_radius = is_first ? outer_radius : 0.0f0
            bottom_radius = is_last ? outer_radius : 0.0f0
            draw_configurable_rectangle(generate_rectangle_vertices(x, top, width, bottom - top), width, bottom - top,
                style.selected_color, clear, 0.0f0, Vec4{Float32}(top_radius, top_radius, bottom_radius, bottom_radius),
                projection_matrix, 1.5f0)
        end
        baseline = row_top + (layout.row_height + size_points * 0.7f0) / 2
        draw_text(font, item.replacement, x + style.padding, baseline, size_points, projection_matrix, style.text_style.color)
        draw_text(font, item.label, x + style.padding + layout.replacement_width + size_points, baseline, size_points,
            projection_matrix, style.label_color)
    end
    draw_rounded_rectangle(current_backend(), generate_rectangle_vertices(x, y, width, height), width, height,
        clear, style.border_color, style.border_width, style.corner_radius, projection_matrix, 1.5f0)
end

"""
How a text editor lays its lines out, for placing its menu: the left of its text (`text_left`, before
scrolling), its first visible line's baseline, the line pitch, and the band lines are visible in.
"""
struct CompletionPlacement
    text_left::Float32
    first_baseline::Float32
    line_height::Float32
    visible_top::Float32
    visible_bottom::Float32
end

"""
The menu's top-left corner: under the start of the word it completes, on the caret's line. `nothing`
while that line is scrolled out of view.
"""
function completion_menu_corner(state::EditorState, menu::CompletionMenu, font, size_points::Real,
    placement::CompletionPlacement)::Union{Nothing,Point2f}
    baseline = placement.first_baseline + (state.cursor.line - state.scroll_offset_y - 1) * placement.line_height
    placement.visible_top <= baseline <= placement.visible_bottom || return nothing
    line = get_lines(state)[state.cursor.line]
    word_x = placement.text_left - state.scroll_offset_x +
             measure_word_width_cached(font, first(line, first(menu.columns) - 1), size_points)
    return Point2f(word_x, baseline + Float32(size_points) * 0.4f0)
end

"""
    show_completion_menu!(state, source, style, font, size_points, placement, projection_matrix)

Queue the open menu, if any, as an overlay under the caret's line — so it is drawn over whatever lies
below the editor rather than clipped by it. Nothing while unfocused or the line is out of view.
"""
function show_completion_menu!(state::EditorState, source, style::CompletionMenuStyle, font, size_points::Real,
    placement::CompletionPlacement, projection_matrix::Mat4{Float32})
    state.is_focused || return nothing
    menu = completion_menu(state, source)
    menu === nothing && return nothing
    corner = completion_menu_corner(state, menu, font, size_points, placement)
    corner === nothing && return nothing
    add_overlay_function(() -> draw_completion_menu(menu, style, corner[1], corner[2], projection_matrix))
    return nothing
end

"""
    completion_menu_press(state, source, style, font, size_points, placement, point) -> Union{Nothing, EditorState}

`state` with the entry pressed at `point` taken, as Tab takes the chosen one; `nothing` when no menu is
open or the press is not on it.
"""
function completion_menu_press(state::EditorState, source, style::CompletionMenuStyle, font, size_points::Real,
    placement::CompletionPlacement, point::Point2f)::Union{Nothing,EditorState}
    state.is_focused || return nothing
    menu = completion_menu(state, source)
    menu === nothing && return nothing
    corner = completion_menu_corner(state, menu, font, size_points, placement)
    corner === nothing && return nothing
    index = completion_menu_row_at(completion_menu_layout(menu, style, corner[1], corner[2]), style, point)
    index === nothing && return nothing
    return accept_completion(state, CompletionMenu(menu.columns, menu.items, index))
end

"""
    completion_menu_hover(state, source, style, font, size_points, placement, point) -> Union{Nothing, EditorState}

`state` with the entry under the pointer chosen, as a dropdown's list follows the pointer — `nothing`
when the pointer is off the menu, on the entry already chosen, or has not moved since it last chose.
"""
function completion_menu_hover(state::EditorState, source, style::CompletionMenuStyle, font, size_points::Real,
    placement::CompletionPlacement, point::Point2f)::Union{Nothing,EditorState}
    state.is_focused || return nothing
    state.completion.pointer == point && return nothing
    menu = completion_menu(state, source)
    menu === nothing && return nothing
    corner = completion_menu_corner(state, menu, font, size_points, placement)
    corner === nothing && return nothing
    index = completion_menu_row_at(completion_menu_layout(menu, style, corner[1], corner[2]), style, point)
    (index === nothing || index == menu.selected) && return nothing
    return EditorState(state; completion=CompletionChoice(index, false, point))
end
