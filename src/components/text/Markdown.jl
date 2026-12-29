struct MarkdownStyle
    normal::TextStyle
    heading::TextStyle
    subheading::TextStyle
    line_spacing::Float32
    indent_size::Float32   # pixels of x-indent per indent level
    code_block::TextEditorStyle  # A fenced code block: the code editor's look, read-only
    inline_code::TextStyle       # A `code` span in body text; scaled with the line it is in
    selection_color::Vec4{Float32}  # Behind selected text, when the view is selectable
    copy_icon::String               # Image file on a code block's copy button; "" draws `MARKDOWN_COPY_GLYPH`
    link_color::Vec4{Float32}       # A `[[link]]`'s text and underline
    link_card::ContainerStyle       # The card a hovered link shows (`Markdown`'s `link_card`)
end

"""
    MarkdownStyle(; normal, heading, subheading, line_spacing, indent_size, code_block, inline_code,
        link_color, link_card)

`code_block` is how a fenced code block is drawn — a `CodeEditorStyle`, so a block in prose looks
like the editor the code would be written in: its unfocused background, border, corner and padding,
and its text style's size and font. The default is the default font (monospace) a tenth smaller than
`normal`.

`inline_code` is the font, size and colour of a `` `code` `` span in body text, drawn on a pill in
`code_block`'s background and border. Its size is relative to `normal`: a span in a heading is
scaled up with the heading. The default is `code_block`'s font at 85 % of `normal`, in `normal`'s
colour.

`selection_color` is drawn behind selected text in a selectable view (`MarkdownSelection`); the
default is `code_block`'s, so a selection reads as the editor's.

`copy_icon` is an image file (an `.svg`, drawn in its own colours) shown on a code block's copy button
in place of the `⧉` glyph; the default, `""`, is the glyph.

`link_color` is the colour of a `[[link]]` (text and underline); `link_card` is the frame of the card
a hovered link opens, when the view is given a `link_card`.
"""
function MarkdownStyle(
    ;
    normal=TextStyle(),
    heading=TextStyle(normal; size_points=round(Int, normal.size_points * 1.6)),
    subheading=TextStyle(normal; size_points=round(Int, normal.size_points * 1.3)),
    line_spacing=4.0f0,
    indent_size=16.0f0,
    code_block=CodeEditorStyle(
        text_style=TextStyle(font_cache_key=DEFAULT_FONT_CACHE_KEY, size_points=normal.size_points * 0.9f0),
        border_width=1.0f0, corner_radius=4.0f0, padding=8.0f0),
    inline_code=TextStyle(normal; font_cache_key=code_block.text_style.font_cache_key,
        size_points=normal.size_points * 0.85f0),
    selection_color=code_block.selection_color,
    copy_icon="",
    link_color=Vec4{Float32}(0.45f0, 0.70f0, 1.0f0, 1.0f0),
    link_card=ContainerStyle(background_color=code_block.background_color_unfocused,
        border_color=code_block.border_color, border_width=1.0f0, padding=10.0f0, corner_radius=6.0f0)
)
    return MarkdownStyle(normal, heading, subheading, line_spacing, indent_size, code_block, inline_code,
        selection_color, String(copy_icon), Vec4{Float32}(link_color), link_card)
end

"""
A place between two characters of a Markdown document: the block it is in (numbered as
`parse_markdown_blocks` returns them) and how many of that block's characters come before it — of
a line's text as drawn, or of a code block's code.
"""
struct MarkdownCaret
    block::Int
    char::Int
end

Base.isless(a::MarkdownCaret, b::MarkdownCaret) = (a.block, a.char) < (b.block, b.char)

"""
What is selected in a `Markdown` view: from `anchor` (where the press was) to `head` (where the
pointer is), in either order, and whether the view holds the keyboard — copy and select-all reach
only a focused view. `MarkdownSelection()` is nothing selected.
"""
struct MarkdownSelection
    anchor::Union{Nothing,MarkdownCaret}
    head::Union{Nothing,MarkdownCaret}
    is_focused::Bool
end

MarkdownSelection() = MarkdownSelection(nothing, nothing, false)

MarkdownSelection(selection::MarkdownSelection; anchor=selection.anchor, head=selection.head,
    is_focused=selection.is_focused) = MarkdownSelection(anchor, head, is_focused)

# Bullet glyphs for five indent levels (0-based)
const _BULLET_GLYPHS = ("•", "◦", "▪", "▫", "‧")

"""
A run of a line: prose (emphasis already applied), the literal text of a `` `code` `` span, a
`[[link]]` — prose that names something else, `link` being what it names (empty for the others) —
or a formula, `math`, whose text is its source with the `\$` either side (what a copy gives).
"""
struct MarkdownSpan
    text::String
    code::Bool
    offset::Int  # Characters of its line's text before it; set by `markdown_words`, 0 before
    link::String
    math::Bool
end

MarkdownSpan(text::AbstractString, code::Bool, offset::Int=0) = MarkdownSpan(String(text), code, offset, "", false)
MarkdownSpan(text::AbstractString, code::Bool, offset::Int, link::AbstractString) =
    MarkdownSpan(String(text), code, offset, String(link), false)

"""A formula span's LaTeX: its text without the `\$` either side."""
markdown_span_latex(span::MarkdownSpan)::SubString{String} = chop(span.text; head=1, tail=1)

is_markdown_link(span::MarkdownSpan)::Bool = !isempty(span.link)

"""
A word of a line holding code: the spans between two spaces of prose, drawn touching. A code span
is never broken, so `` call `f(x)`, then `` keeps `` `f(x)`, `` together, as GitHub does.
"""
const MarkdownWord = Vector{MarkdownSpan}

"""A row of a wrapped line: the words it holds, in place in the line's own."""
const MarkdownWordRun = SubArray{MarkdownWord,1,Vector{MarkdownWord},Tuple{UnitRange{Int}},true}

struct MarkdownLine
    text::String                # The spans' text, joined
    style::TextStyle
    indent_level::Int           # 0 = no indent
    spans::Vector{MarkdownSpan}
    # The spans split at spaces (`markdown_words`), once, as the line is parsed: a line is laid out
    # at every frame, and the parsed blocks are kept (`MARKDOWN_PARSE_CACHE`).
    words::Vector{MarkdownWord}
end

MarkdownLine(spans::Vector{MarkdownSpan}, style::TextStyle, indent_level::Int) =
    MarkdownLine(join(span.text for span in spans), style, indent_level, spans, markdown_words(spans))

"""Whether `line` is laid out span by span: it holds a `code` span, a link or a formula."""
has_inline_code(line::MarkdownLine)::Bool = any(span -> span.code || span.math || is_markdown_link(span), line.spans)

"""
A fenced code block — ```` ```language ```` … ```` ``` ```` (or `~~~`) — drawn as written, in a
panel of its own, coloured as its language (`code_language` of the fence's info string; a language
nothing colours is drawn plain). Its lines are never wrapped: code that runs past the panel is cut
at its edge, as an editor's would be.
"""
struct MarkdownCodeBlock
    code::String
    language::Symbol
end

"""
An image on a line of its own — `![alt](path)` — drawn at its own size in points, or shrunk to the
width it is given, never enlarged. Only a local file is drawn (`markdown_image`); one that is not
is a line saying so instead.
"""
struct MarkdownImageBlock
    alt::String
    picture::AbstractPicture
end

"""
A displayed formula — `\$\$ … \$\$` (on one line or several) or a ```` ```math ```` fence — set in
display style, centred, at the size of body text.
"""
struct MarkdownMathBlock
    latex::String
end

const MarkdownBlock = Union{MarkdownLine,MarkdownCodeBlock,MarkdownImageBlock,MarkdownMathBlock}

"""What a hovered `[[link]]` shows: the view for its target, or `nothing` for no card."""
const LinkCardCallback = Callback{Union{Nothing,AnyView},Tuple{String}}

struct MarkdownView <: AbstractView
    text::String
    style::MarkdownStyle
    horizontal_align::Symbol
    wrap_text::Bool
    base_directory::Union{Nothing,String}  # Where an image's relative path is read from
    selection::Union{Nothing,MarkdownSelection}  # `nothing`: not selectable
    on_selection_change::StateCallback{MarkdownSelection}
    link_card::Union{Nothing,LinkCardCallback}  # What a hovered link shows; `nothing`: none
end

"""
    Markdown(text; style, horizontal_align=:left, wrap_text=true, base_directory=nothing,
        selection=nothing, on_selection_change, link_card=nothing)

`[[Target]]` and `[[Target|shown text]]` are links: the text, in `style.link_color` and underlined, names
`Target`, which this view knows nothing about. Given a `link_card` — a function of the target returning a
view, or `nothing` for no card — a card holding that view floats by the link while the pointer is on it.
A link is not clicked; inside a `` `code` `` span the brackets are text.

`base_directory` is the folder a relative image path is read from — the Markdown file's own, as a
browser reads a page's. Without one, only an absolute path is drawn.

Given a `selection`, the text can be selected as in a read-only `CodeEditor` — pressed and dragged,
a word double-clicked, extended with Shift, all of it with select-all — and copied. Copying gives
the text as it reads, emphasis as plain letters. The state is the caller's: keep it across frames
and store what `on_selection_change` hands back. Without one the view is a picture of its text.
"""
function Markdown(
    text::String;
    style=MarkdownStyle(),
    horizontal_align=:left,
    wrap_text=true,
    base_directory::Union{Nothing,AbstractString}=nothing,
    selection::Union{Nothing,MarkdownSelection}=nothing,
    on_selection_change::S=(new_selection) -> nothing,
    link_card::L=nothing
) where {S,L}  # `S`, `L`: an argument only passed on is compiled for `Function` otherwise
    return MarkdownView(text, style, horizontal_align, wrap_text,
        base_directory === nothing ? nothing : String(base_directory), selection,
        wrap_callback(StateCallback{MarkdownSelection}, on_selection_change),
        link_card === nothing ? nothing : wrap_callback(LinkCardCallback, target -> link_card_view(link_card(target))))
end

# What a `link_card` function gives, wrapped so the card is measured and drawn by static calls.
link_card_view(::Nothing) = nothing
link_card_view(view::AbstractView) = AnyView(view)

@inline function _to_bold_char(c::Char)::Char
    if c >= 'A' && c <= 'Z'
        return Char(Int(c) - Int('A') + 0x1D400)
    elseif c >= 'a' && c <= 'z'
        return Char(Int(c) - Int('a') + 0x1D41A)
    elseif c >= '0' && c <= '9'
        return Char(Int(c) - Int('0') + 0x1D7CE)
    end
    return c
end

@inline function _to_italic_char(c::Char)::Char
    if c >= 'A' && c <= 'Z'
        return Char(Int(c) - Int('A') + 0x1D434)
    elseif c >= 'a' && c <= 'z'
        # Mathematical italic small h is a special code point.
        return c == 'h' ? Char(0x210E) : Char(Int(c) - Int('a') + 0x1D44E)
    end
    return c
end

@inline function _to_bold_italic_char(c::Char)::Char
    if c >= 'A' && c <= 'Z'
        return Char(Int(c) - Int('A') + 0x1D468)
    elseif c >= 'a' && c <= 'z'
        return Char(Int(c) - Int('a') + 0x1D482)
    end
    return c
end

function _map_text_chars(text::AbstractString, mapper::F)::String where {F}
    io = IOBuffer()
    for c in text
        print(io, mapper(c))
    end
    return String(take!(io))
end

function _apply_inline_markdown(text::AbstractString)::String
    # replace passes the full match string (including delimiters) to the function.
    # Process *** before ** before * so longer markers take priority.
    result = replace(String(text), r"\*\*\*([^*]+)\*\*\*" => m -> _map_text_chars(m[4:end-3], _to_bold_italic_char))
    result = replace(result, r"\*\*([^*]+)\*\*" => m -> _map_text_chars(m[3:end-2], _to_bold_char))
    result = replace(result, r"\*([^*]+)\*" => m -> _map_text_chars(m[2:end-1], _to_italic_char))
    return result
end

markdown_heading_prose(text::AbstractString)::String = _map_text_chars(_apply_inline_markdown(text), _to_bold_char)

const MARKDOWN_LINK = r"\[\[([^\[\]|]+)(?:\|([^\[\]]*))?\]\]"

"""
`text` cut into prose and `[[Target]]` / `[[Target|shown]]` links; `prose` is applied to the text
between them, never to a link's.
"""
function markdown_link_spans(text::String, prose::F)::Vector{MarkdownSpan} where {F}
    spans = MarkdownSpan[]
    i = 1
    for link in eachmatch(MARKDOWN_LINK, text)
        link.offset > i && push!(spans, MarkdownSpan(prose(text[i:prevind(text, link.offset)]), false))
        target = String(strip(link[1]))
        shown = link[2] === nothing || isempty(strip(link[2])) ? target : String(strip(link[2]))
        push!(spans, MarkdownSpan(shown, false, 0, target))
        i = link.offset + ncodeunits(link.match)
    end
    i <= ncodeunits(text) && push!(spans, MarkdownSpan(prose(text[i:end]), false))
    return spans
end

"""
`text` cut into prose and `\$formula\$` spans, as Pandoc reads them: a `\$` opens one when a
character other than a space follows it, and the next `\$` with no space before it and no digit
after it closes it — so `costs \$5 and \$6` is prose. `\\\$` is a dollar sign, and `\$\$` is not
inline math. The prose between goes on to `markdown_link_spans`.
"""
function markdown_math_spans(text::String, prose::F)::Vector{MarkdownSpan} where {F}
    occursin('$', text) || return markdown_link_spans(text, prose)
    chars = collect(text)
    spans = MarkdownSpan[]
    pending = IOBuffer()
    flush_prose() = (position(pending) > 0 && append!(spans, markdown_link_spans(String(take!(pending)), prose)))
    n = length(chars)
    i = 1
    while i <= n
        c = chars[i]
        if c == '\\' && i < n && chars[i+1] == '$'
            print(pending, '$')
            i += 2
            continue
        end
        opens = c == '$' && i < n && chars[i+1] != '$' && !isspace(chars[i+1]) && (i == 1 || chars[i-1] != '$')
        if opens
            closing = 0
            j = i + 1
            while j <= n
                if chars[j] == '\\'
                    j += 2
                    continue
                end
                if chars[j] == '$' && !isspace(chars[j-1]) && (j == n || !isdigit(chars[j+1]))
                    closing = j
                    break
                end
                j += 1
            end
            if closing > 0
                flush_prose()
                push!(spans, MarkdownSpan(String(chars[i:closing]), false, 0, "", true))
                i = closing + 1
                continue
            end
        end
        print(pending, c)
        i += 1
    end
    flush_prose()
    return spans
end

"""
`text` cut into prose and `` `code` `` spans, as CommonMark reads them: a span opens at a run of
backticks and closes at the next run of exactly as many, so ``` `` a`b `` ``` holds a backtick; a run
nothing closes is literal text. One space is taken off each end of a span that has one on both, so
``` `` `x` `` ``` is `` `x` ``. `prose` is applied to the text between spans only — code is drawn
as written, never emboldened.
"""
function markdown_inline_spans(text::AbstractString, prose::F)::Vector{MarkdownSpan} where {F}
    s = String(text)
    spans = MarkdownSpan[]
    pending = IOBuffer()
    flush_prose() = (position(pending) > 0 && append!(spans, markdown_math_spans(String(take!(pending)), prose)))
    i = firstindex(s)
    while i <= ncodeunits(s)
        opening = findnext(r"`+", s, i)
        opening === nothing && break
        run_length = length(opening)
        closing = findnext(Regex("(?<!`)`{$run_length}(?!`)"), s, last(opening) + 1)
        if closing === nothing
            print(pending, SubString(s, i, last(opening)))
            i = last(opening) + 1
            continue
        end
        print(pending, SubString(s, i, prevind(s, first(opening))))
        flush_prose()
        code = SubString(s, last(opening) + 1, prevind(s, first(closing)))
        if length(code) >= 2 && startswith(code, ' ') && endswith(code, ' ') && !all(==(' '), code)
            code = SubString(code, 2, lastindex(code) - 1)
        end
        push!(spans, MarkdownSpan(String(code), true))
        i = last(closing) + 1
    end
    print(pending, SubString(s, i))
    flush_prose()
    return spans
end

"""One line of prose: a heading, a bullet, or a paragraph line with its inline emphasis applied."""
function markdown_line(view::MarkdownView, raw_line::AbstractString)::MarkdownLine
    stripped = strip(raw_line)

    if startswith(stripped, "# ")
        heading_text = strip(stripped[3:end])
        return MarkdownLine(markdown_inline_spans(heading_text, markdown_heading_prose), view.style.heading, 0)
    end

    if startswith(stripped, "## ") || startswith(stripped, "### ")
        marker_len = startswith(stripped, "## ") ? 3 : 4
        subheading_text = strip(stripped[marker_len:end])
        return MarkdownLine(markdown_inline_spans(subheading_text, markdown_heading_prose), view.style.subheading, 0)
    end

    # Bullet: detect leading spaces/tabs + "- " for up to 5 indent levels.
    # Each indent level = 2 spaces or 1 tab.
    bullet_match = match(r"^([ \t]*)- (.+)$", raw_line)
    if bullet_match !== nothing
        leading = something(bullet_match.captures[1], "")
        # Count indent level: tabs = 1 level each, every 2 spaces = 1 level.
        tab_count = count(c -> c == '\t', leading)
        space_count = count(c -> c == ' ', leading)
        level = clamp(tab_count + div(space_count, 2), 0, 4)
        glyph = _BULLET_GLYPHS[level+1]
        spans = [MarkdownSpan(glyph * " ", false); markdown_inline_spans(bullet_match.captures[2], _apply_inline_markdown)]
        return MarkdownLine(spans, view.style.normal, level)
    end

    isempty(stripped) && return MarkdownLine(MarkdownSpan[], view.style.normal, 0)
    return MarkdownLine(markdown_inline_spans(raw_line, _apply_inline_markdown), view.style.normal, 0)
end

"""
An image alone on its line: `![alt](path)`, the path optionally in `<…>` and followed by a quoted
title (which is dropped). An image inside a sentence, or wrapped in a link, stays text.
"""
const MARKDOWN_IMAGE_LINE = r"^\s{0,3}!\[([^\]]*)\]\(\s*(?:<([^>]*)>|([^\s)]+))(?:\s+(?:\"[^\"]*\"|'[^']*'))?\s*\)\s*$"

"""Larger than any picture a document means to show; refused before it is decoded."""
const MARKDOWN_IMAGE_MAX_BYTES = 64 * 2^20

"""How often a shown image's file is looked at again, so a picture rewritten on disk is redrawn."""
const MARKDOWN_IMAGE_RECHECK_SECONDS = 2.0

"""
One image file as the document knows it: what was read (`nothing` until the first read lands), the
modification time and size it was read at, and the read in progress. Touched on the render thread
only — the read runs in a task and hands back a value.
"""
mutable struct MarkdownImageEntry
    result::Union{Nothing,AbstractPicture,String}  # The picture, or why there is none
    stamp::Tuple{Float64,Int64}                  # (mtime, size) the result was read at
    task::Union{Nothing,Task}
    started::Float64                             # `time()` the last read was started
end

"""
Every image a document has asked for, by path. Emptied when it grows past a document's worth, as
the code cache is.
"""
const MARKDOWN_IMAGE_CACHE = Dict{String,MarkdownImageEntry}()
const MARKDOWN_IMAGE_CACHE_LIMIT = 64

"""A source naming a scheme (`https:`, `data:`, `file:`) rather than a path. `C:` is a drive, not a scheme."""
markdown_image_is_url(source::AbstractString)::Bool = occursin(r"^[A-Za-z][A-Za-z0-9+.-]+:", source)

"""
The picture `source` names, why there is none, or `nothing` while it is being read. Only a local
file is read: a URL is never fetched, so opening a document makes no request on its reader's behalf.
A relative path is read from `base_directory`; `%20` reads as a space, as a browser would.

Nothing here touches the disk. The file may be on a server that is slow or gone, and a document is
measured and drawn every frame: the file is read in the background (`read_markdown_image`), shown
as a spinner until it lands, and looked at again every `MARKDOWN_IMAGE_RECHECK_SECONDS`.
"""
function markdown_image(source::AbstractString, base_directory::Union{Nothing,String})::Union{Nothing,AbstractPicture,String}
    markdown_image_is_url(source) && return "only local images are shown"
    source = replace(source, "%20" => " ")
    (isabspath(source) || base_directory !== nothing) || return "no folder to read a relative path from"
    path = isabspath(source) ? source : normpath(joinpath(base_directory, source))

    entry = get(MARKDOWN_IMAGE_CACHE, path, nothing)
    if entry === nothing
        length(MARKDOWN_IMAGE_CACHE) >= MARKDOWN_IMAGE_CACHE_LIMIT && empty!(MARKDOWN_IMAGE_CACHE)
        entry = MARKDOWN_IMAGE_CACHE[path] = MarkdownImageEntry(nothing, (0.0, Int64(-1)), nothing, -Inf)
    end
    if entry.task !== nothing && istaskdone(entry.task)
        outcome = try
            fetch(entry.task)::MarkdownImageOutcome
        catch
            ("could not be read", (0.0, Int64(-1)))
        end
        entry.task = nothing
        if outcome isa Tuple
            entry.result, entry.stamp = outcome
        end
    end
    if entry.task === nothing && time() - entry.started >= MARKDOWN_IMAGE_RECHECK_SECONDS
        entry.started = time()
        previous = entry.stamp
        entry.task = @spawn_redrawing read_markdown_image(path, previous)
    end
    return entry.result
end

"""What reading an image gives: `:unchanged`, or the picture or why there is none, and the stamp."""
const MarkdownImageOutcome = Union{Symbol,Tuple{Union{AbstractPicture,String},Tuple{Float64,Int64}}}

"""
Read the image at `path`, on a background thread and GC-safely — unless its `(mtime, size)` is still `previous`,
which is `:unchanged`. Otherwise the picture, or why there is none, with the stamp it was read at.
"""
function read_markdown_image(path::String, previous::Tuple{Float64,Int64})::MarkdownImageOutcome
    info = gcsafe_stat(path)
    isfile(info) || return ("not found: $(basename(path))", (0.0, Int64(-1)))
    stamp = (info.mtime, Int64(info.size))
    stamp == previous && return :unchanged
    info.size > MARKDOWN_IMAGE_MAX_BYTES && return ("larger than $(MARKDOWN_IMAGE_MAX_BYTES ÷ 2^20) MB", stamp)
    picture = try
        # Read GC-safely (`gcsafe_io.jl`), then decoded from memory: a decoder reading the file
        # itself would hold up every thread's garbage collection while the disk is slow.
        lowercase(splitext(path)[2]) == ".svg" && return (SvgPicture(read_svg_drawing(gcsafe_read_string(path))), stamp)
        pixels = decode_image(gcsafe_read(path))
        pixels === nothing ? "could not be read" : RasterPicture(pixels)
    catch
        "could not be read"
    end
    return (picture, stamp)
end

"""
The block an image line becomes: the picture; a spinner while it is read; or a line naming it and
why it is not shown.
"""
function markdown_image_block(view::MarkdownView, image::RegexMatch)::Union{MarkdownImageBlock,MarkdownLine}
    alt = something(image[1], "")
    source = something(image[2], something(image[3], ""))
    picture = markdown_image(source, view.base_directory)
    picture isa AbstractPicture && return MarkdownImageBlock(alt, picture)
    label = isempty(alt) ? basename(source) : alt
    text = picture === nothing ? "$(spinner_frame()) Loading $label…" : "[image: $label] ($picture)"
    return MarkdownLine([MarkdownSpan(text, false)], view.style.normal, 0)
end

"""
A fence opening a code block: up to three spaces, then three or more backticks or tildes, then the
info string. A backtick fence's info string may not hold a backtick (CommonMark), so ```` ```x``` ````
on one line is not a fence.
"""
const MARKDOWN_FENCE_OPEN = r"^( {0,3})(`{3,}|~{3,})(.*)$"
const MARKDOWN_FENCE_CLOSE = r"^ {0,3}(`{3,}|~{3,})\s*$"

"""
A displayed formula starting at line `i`: `\$\$ … \$\$` alone on its line, or opened by a line
starting `\$\$` and closed by the first line ending `\$\$` (an unclosed one runs to the end of the
text). Its source and the line after it, or `nothing` when line `i` opens none.
"""
function markdown_display_math(raw_lines::Vector{<:AbstractString}, i::Int)::Union{Nothing,Tuple{String,Int}}
    first_line = strip(raw_lines[i])
    startswith(first_line, "\$\$") || return nothing
    rest = first_line[3:end]
    if endswith(rest, "\$\$")
        return (String(strip(rest[1:end-2])), i + 1)
    end
    parts = [rest]
    j = i + 1
    while j <= length(raw_lines)
        line = strip(raw_lines[j])
        if endswith(line, "\$\$")
            push!(parts, line[1:end-2])
            return (String(strip(join(parts, '\n'))), j + 1)
        end
        push!(parts, line)
        j += 1
    end
    return (String(strip(join(parts, '\n'))), j)
end

"""
Parsed texts, by text and the three text styles a parse reads (`parse_markdown_blocks`).
"""
const MarkdownParseKey = Tuple{String,TextStyle,TextStyle,TextStyle}

"""
Parsed Markdown, by `MarkdownParseKey`. A view is measured and laid out several times a frame, and
every frame rebuilds it, so without this the same text is split and matched four times a frame for
as long as it is on screen. A text with an image line is never kept: its block changes as the file
loads (a spinner, then the picture) with no change to the text. Like `MARKDOWN_CODE_CACHE`, emptied
when it grows past a screenful of texts.
"""
const MARKDOWN_PARSE_CACHE = Dict{MarkdownParseKey,Vector{MarkdownBlock}}()
const MARKDOWN_PARSE_CACHE_LIMIT = 64

"""
The text as blocks: a `MarkdownLine` per line of prose, a `MarkdownCodeBlock` per fenced block.
A block closes at a fence of the same character at least as long as the one that opened it, or at
the end of the text. Each code line loses as much indentation as its opening fence had.

The result is shared (`MARKDOWN_PARSE_CACHE`): read it, never change it.
"""
function parse_markdown_blocks(view::MarkdownView)::Vector{MarkdownBlock}
    key = (view.text, view.style.normal, view.style.heading, view.style.subheading)
    cached = get(MARKDOWN_PARSE_CACHE, key, nothing)
    cached === nothing || return cached
    blocks, has_image = read_markdown_blocks(view)
    has_image && return blocks
    length(MARKDOWN_PARSE_CACHE) >= MARKDOWN_PARSE_CACHE_LIMIT && empty!(MARKDOWN_PARSE_CACHE)
    MARKDOWN_PARSE_CACHE[key] = blocks
    return blocks
end

"""What `parse_markdown_blocks` returns, parsed afresh, and whether the text has an image line."""
function read_markdown_blocks(view::MarkdownView)::Tuple{Vector{MarkdownBlock},Bool}
    blocks = MarkdownBlock[]
    has_image = false
    raw_lines = split(view.text, '\n')
    i = 1
    while i <= length(raw_lines)
        image = match(MARKDOWN_IMAGE_LINE, raw_lines[i])
        if image !== nothing
            push!(blocks, markdown_image_block(view, image))
            has_image = true
            i += 1
            continue
        end
        display_math = markdown_display_math(raw_lines, i)
        if display_math !== nothing
            latex, i = display_math
            push!(blocks, MarkdownMathBlock(latex))
            continue
        end
        fence = match(MARKDOWN_FENCE_OPEN, raw_lines[i])
        if fence === nothing || (startswith(fence[2], '`') && occursin('`', fence[3]))
            push!(blocks, markdown_line(view, raw_lines[i]))
            i += 1
            continue
        end
        indent = length(fence[1])
        marker = fence[2]
        code_lines = SubString{String}[]
        i += 1
        while i <= length(raw_lines)
            closing = match(MARKDOWN_FENCE_CLOSE, raw_lines[i])
            closing !== nothing && first(closing[1]) == first(marker) && length(closing[1]) >= length(marker) && break
            line = raw_lines[i]
            removable = min(indent, length(line) - length(lstrip(==(' '), line)))
            push!(code_lines, SubString(line, nextind(line, 0, removable + 1)))
            i += 1
        end
        if lowercase(strip(fence[3])) == "math"
            push!(blocks, MarkdownMathBlock(join(code_lines, '\n')))
        else
            push!(blocks, MarkdownCodeBlock(join(code_lines, '\n'), code_language(fence[3])))
        end
        i += 1  # past the closing fence
    end
    return (blocks, has_image)
end

function _line_x_offset(line::MarkdownLine, style::MarkdownStyle)::Float32
    return line.indent_level * style.indent_size
end

markdown_text_view(view::MarkdownView, line::MarkdownLine; wrap_text::Bool) =
    TextLabel(line.text; style=line.style, horizontal_align=view.horizontal_align, vertical_align=:top, wrap_text=wrap_text)

"""
Coloured code blocks, by code and language. Markdown is rebuilt and measured several times a frame,
and Tokenize is not free; a handful of blocks are on screen at once, so the cache is simply emptied
when it grows past that.
"""
const MARKDOWN_CODE_CACHE = Dict{Tuple{String,Symbol},Vector{LineTokenData}}()
const MARKDOWN_CODE_CACHE_LIMIT = 64

function markdown_code_lines(block::MarkdownCodeBlock)::Vector{LineTokenData}
    key = (block.code, block.language)
    cached = get(MARKDOWN_CODE_CACHE, key, nothing)
    cached === nothing || return cached
    length(MARKDOWN_CODE_CACHE) >= MARKDOWN_CODE_CACHE_LIMIT && empty!(MARKDOWN_CODE_CACHE)
    lines = highlight_code(block.code, block.language)
    MARKDOWN_CODE_CACHE[key] = lines
    return lines
end

"""Line pitch in a code block — the `CodeEditor`'s, so a block reads as the editor does."""
markdown_code_line_height(style::MarkdownStyle)::Float32 = Float32(style.code_block.text_style.size_points * 1.2)

function markdown_block_height(view::MarkdownView, block::MarkdownCodeBlock, ::Float32)::Float32
    line_count = length(split(block.code, '\n'))
    return 2 * view.style.code_block.padding + line_count * markdown_code_line_height(view.style)
end

function markdown_block_height(view::MarkdownView, line::MarkdownLine, available_width::Float32)::Float32
    width = max(0.0f0, available_width - _line_x_offset(line, view.style))
    has_inline_code(line) && return markdown_lines_height(line, length(markdown_wrapped_lines(view, line, width)))
    return measure_height(markdown_text_view(view, line; wrap_text=view.wrap_text), width)
end

"""An image's drawn size: its own, in points, or shrunk to `available_width` keeping its shape."""
function markdown_image_size(block::MarkdownImageBlock, available_width::Float32)::Tuple{Float32,Float32}
    width, height = picture_size(block.picture)
    width > available_width || return (width, height)
    return (available_width, width > 0 ? height * available_width / width : 0.0f0)
end

markdown_block_height(::MarkdownView, block::MarkdownImageBlock, available_width::Float32)::Float32 =
    markdown_image_size(block, available_width)[2]

markdown_block_width(::MarkdownView, block::MarkdownImageBlock)::Float32 = picture_size(block.picture)[1]

markdown_block_natural_height(::MarkdownView, block::MarkdownImageBlock)::Float32 = picture_size(block.picture)[2]

function draw_markdown_block(view::MarkdownView, block::MarkdownImageBlock, x::Float32, y::Float32,
    width::Float32, ::Float32, projection_matrix::Mat4{Float32}, ::Point2f, ::Size)
    image_width, image_height = markdown_image_size(block, width)
    image_x = x + calculate_horizontal_offset(width, image_width, view.horizontal_align)
    draw_picture(current_backend(), block.picture, image_x, y, image_width, image_height, projection_matrix)
end

# ── Displayed formulas ───────────────────────────────────────────────────────

"""A displayed formula, laid out in display style, in em of body text."""
markdown_display_formula(block::MarkdownMathBlock)::Math.MathBox = formula_layout(block.latex, get_math_font(), true)

"""Room above and below a displayed formula, as a fraction of body text's size."""
const MARKDOWN_DISPLAY_MATH_MARGIN = 0.3f0

function markdown_block_height(view::MarkdownView, block::MarkdownMathBlock, ::Float32)::Float32
    box = markdown_display_formula(block)
    size = view.style.normal.size_points
    return (box.height + box.depth + 2MARKDOWN_DISPLAY_MATH_MARGIN) * size
end

markdown_block_natural_height(view::MarkdownView, block::MarkdownMathBlock)::Float32 =
    markdown_block_height(view, block, 0.0f0)

markdown_block_width(view::MarkdownView, block::MarkdownMathBlock)::Float32 =
    markdown_display_formula(block).width * view.style.normal.size_points

"""Where a displayed formula's left end and baseline are, centred across `width`."""
function markdown_display_formula_origin(view::MarkdownView, block::MarkdownMathBlock, x::Float32, y::Float32,
    width::Float32)::Tuple{Float32,Float32}
    box = markdown_display_formula(block)
    size = view.style.normal.size_points
    left = x + max(0.0f0, (width - box.width * size) / 2)
    return (left, y + (MARKDOWN_DISPLAY_MATH_MARGIN + box.height) * size)
end

function draw_markdown_block(view::MarkdownView, block::MarkdownMathBlock, x::Float32, y::Float32,
    width::Float32, height::Float32, projection_matrix::Mat4{Float32}, ::Point2f, ::Size)
    left, baseline = markdown_display_formula_origin(view, block, x, y, width)
    style = view.style.normal
    draw_formula(markdown_display_formula(block), get_math_font(), left, baseline, style.size_points, style.color,
        FORMULA_ERROR_COLOR, projection_matrix; clip_bounds_points=Rectangle(x, y, width, height))
end

"""A block's height laid out on one line, as `measure` reports it."""
markdown_block_natural_height(view::MarkdownView, block::MarkdownCodeBlock)::Float32 = markdown_block_height(view, block, 0.0f0)
markdown_block_natural_height(view::MarkdownView, line::MarkdownLine)::Float32 =
    has_inline_code(line) ? markdown_lines_height(line, 1) : measure(markdown_text_view(view, line; wrap_text=false))[2]

# ── Lines holding `code` spans ───────────────────────────────────────────────
# A line with no span is one `TextLabel`, exactly as it always was. A line with one is laid out here,
# span by span, with `TextLabel`'s metrics — the same descender allowance and greedy wrap at spaces — so it
# lines up with the prose around it. Its rows are set further apart than prose
# (`MARKDOWN_INLINE_CODE_PITCH`), so the pills can stand clear of the text without touching the
# pills of the row above.

"""The inline-code style for `line`: `inline_code` scaled as `line`'s style is to `normal`."""
markdown_inline_code_style(view::MarkdownView, line::MarkdownLine)::TextStyle =
    TextStyle(view.style.inline_code;
        size_points=view.style.inline_code.size_points * line.style.size_points / view.style.normal.size_points)

"""Room either side of a span's text inside its pill."""
markdown_inline_code_padding(code_style::TextStyle)::Float32 = 0.45f0 * code_style.size_points

"""
How far a pill reaches past the line's own text above and below, and the pitch of a line holding
code, both as fractions of the line's size: the pill is the text's height plus this either side, and
a row is the pill plus a gap of a tenth, so the pills of wrapped rows never touch.
"""
const MARKDOWN_INLINE_CODE_PILL_GROWTH = 0.1f0
const MARKDOWN_INLINE_CODE_PITCH = 1.0f0 + 2 * MARKDOWN_INLINE_CODE_PILL_GROWTH + 0.1f0

"""
The pitch of `line`'s rows: room for code pills (and links, laid out with them), or prose's own for a
line holding only formulas — and more where a formula reaches further above or below its baseline
than that leaves room for, a tenth of the size clear of the next row. Every row of the line gets it.
"""
function markdown_inline_code_pitch(line::MarkdownLine)::Float32
    size = Float32(line.style.size_points)
    pills = any(span -> span.code || is_markdown_link(span), line.spans)
    pitch = pills ? MARKDOWN_INLINE_CODE_PITCH * size : size
    gap = 0.1f0 * size
    for span in line.spans
        span.math || continue
        box = markdown_inline_formula(span)
        # The baseline sits (pitch + size) / 2 below a row's top and (pitch − size) / 2 above its bottom.
        pitch = max(pitch, 2 * (box.height * size + gap) - size, 2 * (box.depth * size + gap) + size)
    end
    return pitch
end

"""A formula span laid out inline (text style), in em of its line's size."""
markdown_inline_formula(span::MarkdownSpan)::Math.MathBox = formula_layout(markdown_span_latex(span), get_math_font(), false)

"""The baseline of row `k` of a line holding code laid out from `y`: half the extra pitch above its text."""
markdown_inline_code_baseline(line::MarkdownLine, y::Float32, k::Int)::Float32 =
    y + line.style.size_points + (markdown_inline_code_pitch(line) - line.style.size_points) / 2 +
    (k - 1) * markdown_inline_code_pitch(line)

markdown_lines_height(line::MarkdownLine, line_count::Int)::Float32 =
    Float32(line_count * markdown_inline_code_pitch(line) + line.style.size_points * 0.3f0 + 2.0f0)

function markdown_words(spans::Vector{MarkdownSpan})::Vector{MarkdownWord}
    words = MarkdownWord[]
    word = MarkdownSpan[]
    offset = 0  # Characters of the line's text before the piece in hand
    for span in spans
        if span.code || span.math
            push!(word, MarkdownSpan(span.text, span.code, offset, "", span.math))
            offset += length(span.text)
            continue
        end
        for (k, part) in enumerate(split(span.text, ' '))
            if k > 1
                isempty(word) || push!(words, word)
                word = MarkdownSpan[]
                offset += 1  # The space
            end
            isempty(part) || push!(word, MarkdownSpan(String(part), false, offset, span.link))
            offset += length(part)
        end
    end
    isempty(word) || push!(words, word)
    return words
end

function markdown_span_width(line::MarkdownLine, code_style::TextStyle, span::MarkdownSpan)::Float32
    span.math && return markdown_inline_formula(span).width * line.style.size_points
    span.code || return measure_word_width_cached(get_font(line.style), span.text, line.style.size_points)
    return measure_word_width_cached(get_font(code_style), span.text, code_style.size_points) +
           2 * markdown_inline_code_padding(code_style)
end

markdown_word_width(line::MarkdownLine, code_style::TextStyle, word::MarkdownWord)::Float32 =
    sum(span -> markdown_span_width(line, code_style, span), word; init=0.0f0)

"""
`line`'s words broken into lines no wider than `width` (a word wider than that has a line of its
own and is cut at the edge), each with its width. Not wrapping, it is one line.
"""
function markdown_wrapped_lines(view::MarkdownView, line::MarkdownLine, width::Float32)::Vector{Tuple{MarkdownWordRun,Float32}}
    code_style = markdown_inline_code_style(view, line)
    space_width = measure_word_width_cached(get_font(line.style), " ", line.style.size_points)
    lines = Tuple{MarkdownWordRun,Float32}[]
    first = 1  # The current row's first word
    current_width = 0.0f0
    for (k, word) in enumerate(line.words)
        word_width = markdown_word_width(line, code_style, word)
        if k > first && view.wrap_text && current_width + space_width + word_width > width
            push!(lines, (markdown_word_run(line, first:k-1), current_width))
            first, current_width = k, 0.0f0
        end
        current_width += (k == first ? 0.0f0 : space_width) + word_width
    end
    push!(lines, (markdown_word_run(line, first:length(line.words)), current_width))
    return lines
end

markdown_word_run(line::MarkdownLine, range::UnitRange{Int})::MarkdownWordRun = view(line.words, range)

"""
Draw a line holding `code` spans: its spans' pills, its text, or both. The two are separate passes so
a selection can be drawn between them — over the pills, under the text.
"""
function draw_markdown_inline_code_line(view::MarkdownView, line::MarkdownLine, x::Float32, y::Float32,
    width::Float32, height::Float32, projection_matrix::Mat4{Float32}; pills::Bool=true, text::Bool=true,
    cursor_position::Union{Nothing,Point2f}=nothing, window_size::Union{Nothing,Size}=nothing)
    font = get_font(line.style)
    size_points = line.style.size_points
    code_style = markdown_inline_code_style(view, line)
    code_font = get_font(code_style)
    padding = markdown_inline_code_padding(code_style)
    pill = view.style.code_block
    space_width = measure_word_width_cached(font, " ", size_points)
    clip = Rectangle(x, y, width, height)
    # The pill is the line's text height — from the prose's ascenders to its descenders — and
    # `MARKDOWN_INLINE_CODE_PILL_GROWTH` more either side, which the row's pitch leaves room for.
    growth = MARKDOWN_INLINE_CODE_PILL_GROWTH * size_points
    pill_top = 0.8f0 * size_points + growth
    pill_height = Float32(size_points) + 2 * growth
    for (k, (words, line_width)) in enumerate(markdown_wrapped_lines(view, line, width))
        baseline = markdown_inline_code_baseline(line, y, k)
        baseline - size_points > y + height && break
        span_x = x + calculate_horizontal_offset(width, line_width, view.horizontal_align)
        for (k, word) in enumerate(words)
            k > 1 && (span_x += space_width)
            for span in word
                span_width = markdown_span_width(line, code_style, span)
                if span.code
                    if pills
                        vertices = generate_rectangle_vertices(span_x, baseline - pill_top, span_width, pill_height)
                        draw_rounded_rectangle(current_backend(), vertices, span_width, pill_height,
                            pill.background_color_unfocused, pill.border_color, pill.border_width,
                            min(pill.corner_radius, pill_height / 2), projection_matrix, 1.5f0)
                    end
                    text && draw_text(code_font, span.text, span_x + padding, baseline, code_style.size_points,
                        projection_matrix, code_style.color; clip_bounds_points=clip)
                elseif text && span.math
                    draw_formula(markdown_inline_formula(span), get_math_font(), span_x, baseline, size_points,
                        line.style.color, FORMULA_ERROR_COLOR, projection_matrix; clip_bounds_points=clip)
                elseif text && is_markdown_link(span)
                    draw_text(font, span.text, span_x, baseline, size_points, projection_matrix, view.style.link_color;
                        clip_bounds_points=clip)
                    underline = generate_rectangle_vertices(span_x, baseline + 0.15f0 * size_points, span_width, 1.0f0)
                    draw_rounded_rectangle(current_backend(), underline, span_width, 1.0f0,
                        view.style.link_color, view.style.link_color, 0.0f0, 0.0f0, projection_matrix, 1.5f0)
                    # Half a space either side, so the pointer crossing the gap between a link's words stays on it.
                    hit = Rectangle(span_x - space_width / 2, baseline - size_points, span_width + space_width, 1.3f0 * size_points)
                    cursor_position === nothing || window_size === nothing || view.link_card === nothing ||
                        draw_markdown_link_card(view, span.link, hit, projection_matrix, cursor_position, window_size)
                elseif text
                    draw_text(font, span.text, span_x, baseline, size_points, projection_matrix, line.style.color;
                        clip_bounds_points=clip)
                end
                span_x += span_width
            end
        end
    end
end

"""How wide a link's card is, and how far it stands from the link [points]."""
const MARKDOWN_LINK_CARD_WIDTH = 380.0f0
const MARKDOWN_LINK_CARD_GAP = 4.0f0

"""
Where a link's card goes for a link at `anchor`: under it, or over it when there is no room below,
and inside the window either way.
"""
function markdown_link_card_rect(anchor::Rectangle, width::Float32, height::Float32, window_size::Size)::Rectangle
    below = anchor.y + anchor.height + MARKDOWN_LINK_CARD_GAP
    top = below + height <= window_size.height ? below : anchor.y - MARKDOWN_LINK_CARD_GAP - height
    return Rectangle(clamp(anchor.x, 0.0f0, max(0.0f0, window_size.width - width)),
        clamp(top, 0.0f0, max(0.0f0, window_size.height - height)), width, height)
end

"""
While the pointer is on the link at `anchor`, ask the view's `link_card` for what `target` shows and
draw it in a card over everything. Nothing is remembered between frames: the card is there while the
pointer is on the link, and it holds nothing to click, so reaching for it closes it.
"""
function draw_markdown_link_card(view::MarkdownView, target::String, anchor::Rectangle,
    projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    (anchor.x <= cursor_position[1] <= anchor.x + anchor.width &&
     anchor.y <= cursor_position[2] <= anchor.y + anchor.height) || return
    content = view.link_card(target)
    content === nothing && return
    style = view.style.link_card
    inner_width = MARKDOWN_LINK_CARD_WIDTH - 2 * style.padding
    height = min(measure_height(content, inner_width) + 2 * style.padding, window_size.height - 2 * MARKDOWN_LINK_CARD_GAP)
    card = markdown_link_card_rect(anchor, MARKDOWN_LINK_CARD_WIDTH, Float32(height), window_size)
    add_overlay_function() do
        interpret_view(Container(content; style=style), card.x, card.y, card.width, card.height,
            projection_matrix, cursor_position, window_size)
    end
    return
end

"""The widest code line and the padding either side: what a block needs not to cut its code."""
function markdown_block_width(view::MarkdownView, block::MarkdownCodeBlock)::Float32
    text_style = view.style.code_block.text_style
    font = get_font(text_style)
    widest = maximum(line -> measure_word_width_cached(font, line, text_style.size_points),
        split(block.code, '\n'); init=0.0f0)
    return Float32(widest + 2 * view.style.code_block.padding)
end

function markdown_block_width(view::MarkdownView, line::MarkdownLine)::Float32
    x_offset = _line_x_offset(line, view.style)
    has_inline_code(line) || return measure(markdown_text_view(view, line; wrap_text=false))[1] + x_offset
    widest = maximum(last, markdown_wrapped_lines(view, line, Inf32))
    return widest + 2.0f0 + x_offset
end

"""What a block draws under its selection: a code block's panel, a line's `code` pills."""
draw_markdown_block_background(::MarkdownView, ::MarkdownBlock, ::Float32, ::Float32, ::Float32, ::Float32,
    ::Mat4{Float32}) = nothing

function draw_markdown_block_background(view::MarkdownView, line::MarkdownLine, x::Float32, y::Float32,
    width::Float32, height::Float32, projection_matrix::Mat4{Float32})
    has_inline_code(line) || return
    x_offset = _line_x_offset(line, view.style)
    draw_markdown_inline_code_line(view, line, x + x_offset, y, max(0.0f0, width - x_offset), height,
        projection_matrix; text=false)
end

function draw_markdown_block_background(view::MarkdownView, ::MarkdownCodeBlock, x::Float32, y::Float32,
    width::Float32, height::Float32, projection_matrix::Mat4{Float32})
    style = view.style.code_block
    draw_rounded_rectangle(current_backend(), generate_rectangle_vertices(x, y, width, height), width, height,
        style.background_color_unfocused, style.border_color, style.border_width, style.corner_radius,
        projection_matrix, 1.5f0)
end

function draw_markdown_block(view::MarkdownView, block::MarkdownCodeBlock, x::Float32, y::Float32,
    width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, ::Size)
    style = view.style.code_block
    font = get_font(style.text_style)
    size_points = style.text_style.size_points
    line_height = markdown_code_line_height(view.style)
    clip = Rectangle(x + style.padding, y, max(0.0f0, width - 2 * style.padding), height)
    for (k, line_data) in enumerate(markdown_code_lines(block))
        baseline = y + style.padding + size_points + (k - 1) * line_height
        render_line_from_cache(line_data, font, x + style.padding, baseline, size_points, projection_matrix;
            clip_bounds_points=clip)
    end
    view.selection === nothing || draw_markdown_copy_button(view, block, x, y, width, projection_matrix, cursor_position)
end

# ── A code block's copy button ───────────────────────────────────────────────

const MARKDOWN_COPY_GLYPH = "⧉"
const MARKDOWN_COPIED_GLYPH = "✓"
"""How long a block's button reads as copied after it was pressed [s]."""
const MARKDOWN_COPIED_DURATION_S = 1.5

"""The code last copied by a block's button, and when — the block holding it shows the tick."""
const MARKDOWN_COPIED_CODE = Ref{Tuple{String,Float64}}(("", 0.0))

"""
The copy button of the code block drawn at `(x, y)` across `width`: a square in its upper right
corner, a code line high plus a margin. Only a selectable view has one — a view that is a picture
of its text (a sheet's text element, an export) is not operated.
"""
function markdown_copy_button_rect(view::MarkdownView, x::Float32, y::Float32, width::Float32)::Rectangle
    inset = view.style.code_block.padding / 2
    side = markdown_code_line_height(view.style) + inset
    return Rectangle(x + width - inset - side, y + inset, side, side)
end

markdown_code_just_copied(block::MarkdownCodeBlock)::Bool =
    MARKDOWN_COPIED_CODE[][1] == block.code && time() - MARKDOWN_COPIED_CODE[][2] < MARKDOWN_COPIED_DURATION_S

function copy_markdown_code_block(block::MarkdownCodeBlock)
    copy_to_clipboard(block.code)
    MARKDOWN_COPIED_CODE[] = (block.code, time())
    request_redraw!()
end

function draw_markdown_copy_button(view::MarkdownView, block::MarkdownCodeBlock, x::Float32, y::Float32,
    width::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f)
    style = view.style.code_block
    rect = markdown_copy_button_rect(view, x, y, width)
    hovered = hit_test(rect.x, rect.y, rect.width, rect.height, cursor_position[1], cursor_position[2])
    # Drawn over the code in the panel's own colour, so a first line running under it is covered.
    background = hovered ? style.line_highlight_color : style.background_color_unfocused
    draw_rounded_rectangle(current_backend(), generate_rectangle_vertices(rect.x, rect.y, rect.width, rect.height),
        rect.width, rect.height, background, style.border_color, hovered ? style.border_width : 0.0f0,
        style.corner_radius, projection_matrix, 1.5f0)

    copied = markdown_code_just_copied(block)
    copied && request_redraw_after!(MARKDOWN_COPIED_DURATION_S - (time() - MARKDOWN_COPIED_CODE[][2]))
    if !copied && !isempty(view.style.copy_icon)
        inset = rect.width / 5
        interpret_view(Image(view.style.copy_icon), rect.x + inset, rect.y + inset, rect.width - 2inset,
            rect.height - 2inset, projection_matrix, cursor_position, Size(rect.width, rect.height))
        return
    end
    glyph = copied ? MARKDOWN_COPIED_GLYPH : MARKDOWN_COPY_GLYPH
    font = get_font(style.text_style)
    size_points = 1.2f0 * style.text_style.size_points
    glyph_width = measure_word_width_cached(font, glyph, size_points)
    color = hovered || copied ? style.current_line_number_color : style.line_number_color
    draw_text(font, glyph, rect.x + (rect.width - glyph_width) / 2,
        rect.y + (rect.height + 0.7f0 * size_points) / 2, size_points, projection_matrix, color)
end

function draw_markdown_block(view::MarkdownView, line::MarkdownLine, x::Float32, y::Float32,
    width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    x_offset = _line_x_offset(line, view.style)
    if has_inline_code(line)
        return draw_markdown_inline_code_line(view, line, x + x_offset, y, max(0.0f0, width - x_offset), height,
            projection_matrix; pills=false, cursor_position, window_size)
    end
    interpret_view(markdown_text_view(view, line; wrap_text=view.wrap_text), x + x_offset, y,
        max(0.0f0, width - x_offset), height, projection_matrix, cursor_position, window_size)
end

function measure(view::MarkdownView)::Tuple{Float32,Float32}
    blocks = parse_markdown_blocks(view)
    isempty(blocks) && return (0.0f0, 0.0f0)

    max_width = 0.0f0
    total_height = 0.0f0
    for block in blocks
        max_width = max(max_width, markdown_block_width(view, block))
        total_height += markdown_block_natural_height(view, block)
    end

    total_height += max(0, length(blocks) - 1) * view.style.line_spacing
    return (max_width, total_height)
end

function measure_width(view::MarkdownView, available_height::Float32)::Float32
    max_width = 0.0f0
    for block in parse_markdown_blocks(view)
        max_width = max(max_width, markdown_block_width(view, block))
    end
    return max_width
end

function measure_height(view::MarkdownView, available_width::Float32)::Float32
    blocks = parse_markdown_blocks(view)
    isempty(blocks) && return 0.0f0
    total_height = sum(block -> markdown_block_height(view, block, available_width), blocks)
    return total_height + max(0, length(blocks) - 1) * view.style.line_spacing
end

function apply_layout(view::MarkdownView, x::Float32, y::Float32, width::Float32, height::Float32)
    return (x, y, width, height)
end

"""
Each block with the top and height it is drawn at, from `y` down — the one layout drawing, selecting
and hit-testing all read.
"""
function markdown_block_layout(view::MarkdownView, y::Float32, width::Float32)::Vector{Tuple{MarkdownBlock,Float32,Float32}}
    layout = Tuple{MarkdownBlock,Float32,Float32}[]
    current_y = y
    for block in parse_markdown_blocks(view)
        block_height = markdown_block_height(view, block, width)
        push!(layout, (block, current_y, block_height))
        current_y += block_height + view.style.line_spacing
    end
    return layout
end

function interpret_view(view::MarkdownView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    for (k, (block, top, block_height)) in enumerate(markdown_block_layout(view, y, width))
        draw_markdown_block_background(view, block, x, top, width, block_height, projection_matrix)
        chars = markdown_selected_chars(view.selection, k, block)
        chars === nothing || draw_markdown_selection(view, block, chars, x, top, width, projection_matrix)
        draw_markdown_block(view, block, x, top, width, block_height, projection_matrix, cursor_position, window_size)
    end
end

function preferred_width(::MarkdownView)::Bool
    return true
end

function preferred_height(::MarkdownView)::Bool
    return true
end
