#TODO now we might as well have a containerstyle for normal and focus state.
"""
Style structure for text editors (CodeEditor and TextBox).
This replaces the separate CodeEditorStyle and TextBoxStyle structures.
"""
struct TextEditorStyle
    text_style::TextStyle
    background_color_focused::Vec4{Float32}
    background_color_unfocused::Vec4{Float32}
    border_color::Vec4{Float32}
    border_width::Float32
    corner_radius::Float32
    padding::Float32
    cursor_color::Vec4{Float32}
    selection_color::Vec4{Float32}
    line_highlight_color::Vec4{Float32}  # Band behind `CodeEditor`'s `highlighted_lines`
    border_color_focused::Vec4{Float32}  # The border while focused; the unfocused one by default
    border_width_focused::Float32
    line_number_color::Vec4{Float32}          # `CodeEditor`'s line numbers
    current_line_number_color::Vec4{Float32}  # The cursor line's number while focused
    misspelling_color::Vec4{Float32}          # The wavy line under a misspelled word (`spelling.jl`)
end

"""
Create a TextEditorStyle with default values suitable for CodeEditor (dark theme).
"""
function CodeEditorStyle(;
    text_style=TextStyle(),
    background_color_focused=Vec4{Float32}(0.06f0, 0.08f0, 0.12f0, 1.0f0),  # Much darker with blue tone
    background_color_unfocused=Vec4{Float32}(0.08f0, 0.10f0, 0.14f0, 1.0f0), # Slightly lighter when not focused
    border_color=Vec4{Float32}(0.15f0, 0.18f0, 0.25f0, 1.0f0),              # Darker border with blue tone
    border_width=1.5f0,
    corner_radius=6.0f0,
    padding=12.0f0,
    cursor_color=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 0.8f0),  # White cursor for visibility on dark background
    selection_color=Vec4{Float32}(0.4f0, 0.6f0, 0.9f0, 0.5f0),  # Light blue selection color
    line_highlight_color=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 0.06f0),  # A faint lift, not a selection
    border_color_focused=border_color,
    border_width_focused=border_width,
    line_number_color=Vec4{Float32}(0.5f0, 0.53f0, 0.6f0, 0.7f0),
    current_line_number_color=Vec4{Float32}(0.9f0, 0.9f0, 0.9f0, 1.0f0),
    misspelling_color=Vec4{Float32}(0.9f0, 0.3f0, 0.3f0, 1.0f0)
)
    return TextEditorStyle(text_style, background_color_focused, background_color_unfocused, border_color, border_width, corner_radius, padding, cursor_color, selection_color, line_highlight_color, border_color_focused, border_width_focused, line_number_color, current_line_number_color, misspelling_color)
end

"""
Create a TextEditorStyle with default values suitable for TextBox (light theme).
"""
function TextBoxStyle(;
    text_style=TextStyle(),
    background_color_focused=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),    # White when focused
    background_color_unfocused=Vec4{Float32}(0.95f0, 0.95f0, 0.95f0, 1.0f0), # Light gray when not focused
    border_color=Vec4{Float32}(0.5f0, 0.5f0, 0.5f0, 1.0f0),
    border_width=1.0f0,
    corner_radius=8.0f0,
    padding=10.0f0,
    cursor_color=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.8f0),  # Black cursor for visibility on white background
    selection_color=Vec4{Float32}(0.4f0, 0.6f0, 0.9f0, 0.5f0),  # Light blue selection color
    line_highlight_color=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.05f0),  # A faint shade, not a selection
    border_color_focused=border_color,
    border_width_focused=border_width,
    line_number_color=Vec4{Float32}(0.5f0, 0.53f0, 0.6f0, 0.7f0),
    current_line_number_color=Vec4{Float32}(0.9f0, 0.9f0, 0.9f0, 1.0f0),
    misspelling_color=Vec4{Float32}(0.9f0, 0.3f0, 0.3f0, 1.0f0)
)
    return TextEditorStyle(text_style, background_color_focused, background_color_unfocused, border_color, border_width, corner_radius, padding, cursor_color, selection_color, line_highlight_color, border_color_focused, border_width_focused, line_number_color, current_line_number_color, misspelling_color)
end

"""
Generic constructor for TextEditorStyle with all parameters.
"""
function TextEditorStyle(;
    text_style=TextStyle(),
    background_color_focused=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    background_color_unfocused=Vec4{Float32}(0.95f0, 0.95f0, 0.95f0, 1.0f0),
    border_color=Vec4{Float32}(0.5f0, 0.5f0, 0.5f0, 1.0f0),
    border_width=1.0f0,
    corner_radius=8.0f0,
    padding=10.0f0,
    cursor_color=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.8f0),
    selection_color=Vec4{Float32}(0.4f0, 0.6f0, 0.9f0, 0.5f0),
    line_highlight_color=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 0.06f0),  # A faint lift, not a selection
    border_color_focused=border_color,
    border_width_focused=border_width,
    line_number_color=Vec4{Float32}(0.5f0, 0.53f0, 0.6f0, 0.7f0),
    current_line_number_color=Vec4{Float32}(0.9f0, 0.9f0, 0.9f0, 1.0f0),
    misspelling_color=Vec4{Float32}(0.9f0, 0.3f0, 0.3f0, 1.0f0)
)
    return TextEditorStyle(text_style, background_color_focused, background_color_unfocused, border_color, border_width, corner_radius, padding, cursor_color, selection_color, line_highlight_color, border_color_focused, border_width_focused, line_number_color, current_line_number_color, misspelling_color)
end

"""
    control_height(style) -> Float32
    control_height(text_style, padding) -> Float32

The height of a one-line control — a text field, a dropdown's button: its text's size, its padding
above and below, and a point. Every one-line control is measured here, so controls given the same
text size and padding are the same height and line up in a row.
"""
control_height(text_style::TextStyle, padding::Real)::Float32 = Float32(text_style.size_points + 2 * padding + 1)
control_height(style::TextEditorStyle)::Float32 = control_height(style.text_style, style.padding)

"""
    judged_style(style, invalid_style, is_valid, text) -> TextEditorStyle

The style a one-line field is drawn in: `invalid_style` while `is_valid(text)` is false, `style`
otherwise or when either is `nothing`. `TextField` and `FormattedTextField` judge through it.

The answer is asserted to be a `Bool`, so a check whose return type is not inferred costs a type
check here and no run-time dispatch — the `!` of a value of no known type is one, which
`juliac --trim` rejects in the field's constructor.
"""
judged_style(style::TextEditorStyle, ::Nothing, is_valid, text::String) = style
judged_style(style::TextEditorStyle, ::TextEditorStyle, ::Nothing, text::String) = style
judged_style(style::TextEditorStyle, invalid_style::TextEditorStyle, is_valid::F, text::String) where {F} =  # `F`: called, so compiled for its type
    (is_valid(text)::Bool) ? style : invalid_style
