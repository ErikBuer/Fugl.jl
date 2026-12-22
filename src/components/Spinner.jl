const DEFAULT_SPINNER_SYMBOLS = ['', '', '', '', '', '', '', '', '', '', '', '']


# Alternative spinner symbol sets
const DOTS_SPINNER = ['⣾', '⣽', '⣻', '⢿', '⡿', '⣟', '⣯', '⣷']
const DOTS_SPINNER_LONG = ['⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏']
const ARROWS_SPINNER = ['←', '↖', '↑', '↗', '→', '↘', '↓', '↙']
const BARS_SPINNER = ['|', '/', '-', '\\']
const CIRCLE_SPINNER = ['', '', '', '', '', '', '']

"""
The glyph of `symbols` showing now, a new one every `interval_seconds`: a spinner with no state to
keep, for a view rebuilt every frame. Every spinner drawn this way turns in step. The default is
the Julia spinner — the Julia logo at twelve turns (U+E850–U+E85B, in JuliaMono).
"""
function spinner_frame(symbols::AbstractVector{Char}=DEFAULT_SPINNER_SYMBOLS; interval_seconds::Real=0.1)::Char
    now = time()
    # Kept a float: the step count since the epoch (~1.8e10 at 0.1 s) overflows a 32-bit Int.
    step = floor(now / interval_seconds)
    # The window draws only when asked, so a spinner asks for the frame its next glyph shows in.
    request_redraw_after!((step + 1) * interval_seconds - now)
    return symbols[Int(mod(step, length(symbols)))+1]
end

struct SpinnerView <: AbstractView
    symbols::Vector{Char}
    interval_seconds::Float64
    text_style::TextStyle
end

"""
    Spinner(symbols=DEFAULT_SPINNER_SYMBOLS; interval_seconds=0.1, text_style=TextStyle())

A glyph that turns while it is drawn. It keeps no state: the glyph shown is read from the clock
(`spinner_frame`), so a spinner rebuilt every frame turns on its own and every spinner of one set
turns in step. To stop one, stop drawing it.

# Arguments
- `symbols::Vector{Char}`: The glyphs to cycle through
- `interval_seconds::Float64`: Time between glyphs (default: 0.1)
- `text_style::TextStyle`: Text styling for the glyph
"""
Spinner(
    symbols::Vector{Char}=DEFAULT_SPINNER_SYMBOLS;
    interval_seconds::Real=0.1,
    text_style::TextStyle=TextStyle()
) = SpinnerView(symbols, Float64(interval_seconds), text_style)

current_symbol_text(view::SpinnerView)::String =
    string(spinner_frame(view.symbols; interval_seconds=view.interval_seconds))

spinner_text(view::SpinnerView) = TextLabel(current_symbol_text(view), style=view.text_style)

function measure(view::SpinnerView)::Tuple{Float32,Float32}
    return (measure_width(view, 0.0f0), measure_height(view, 0.0f0))
end

function measure_width(view::SpinnerView, available_height::Float32)::Float32
    font = get_font(view.text_style)
    return measure_word_width_cached(font, current_symbol_text(view), view.text_style.size_points) + 2.0f0
end

function measure_height(view::SpinnerView, available_width::Float32)::Float32
    return Float32(view.text_style.size_points) * 1.3f0 + 2.0f0
end

function interpret_view(view::SpinnerView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    interpret_view(spinner_text(view), x, y, width, height, projection_matrix, cursor_position, window_size)
end

function detect_click(view::SpinnerView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    return detect_click(spinner_text(view), mouse_state, x, y, width, height, parent_z)
end

preferred_width(view::SpinnerView)::Bool = true

preferred_height(view::SpinnerView)::Bool = true

# Convenience functions for different spinner types
"""Create a dots spinner with Braille patterns"""
DotsSpinner(args...; kwargs...) = Spinner(DOTS_SPINNER, args...; kwargs...)

"""Create an arrows spinner"""
ArrowsSpinner(args...; kwargs...) = Spinner(ARROWS_SPINNER, args...; kwargs...)

"""Create a simple bars spinner"""
BarsSpinner(args...; kwargs...) = Spinner(BARS_SPINNER, args...; kwargs...)

"""Create a long Braille-dots spinner"""
DotsLongSpinner(args...; kwargs...) = Spinner(DOTS_SPINNER_LONG, args...; kwargs...)

"""Create a circle/arc spinner"""
CircleSpinner(args...; kwargs...) = Spinner(CIRCLE_SPINNER, args...; kwargs...)
