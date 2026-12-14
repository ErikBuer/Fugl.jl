"""
    ColorFieldState

State of a `ColorField`: the color being edited (as a `ColorPickerState`),
whether the picker panel is open, and the hex text field's own editor state.

The hex text is stored rather than derived so it can hold what the user is *typing* — a
half-finished `#1A` is not yet a color, and rewriting the field from the picker on every
keystroke would fight the caret.
"""
struct ColorFieldState
    picker::ColorPickerState
    is_open::Bool
    hex_editor::EditorState
end

"""
    ColorFieldState(; color, is_open=false)

Start from an RGBA color (default opaque white); the hex text is seeded from it.
"""
function ColorFieldState(;
    color::Vec4{Float32}=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    is_open::Bool=false
)
    return ColorFieldState(ColorPickerState(color), is_open, EditorState(color_to_hex(color)))
end

"""
    ColorFieldState(color::Vec4{Float32})
"""
ColorFieldState(color::Vec4{Float32}) = ColorFieldState(; color=color)

"""
    ColorFieldState(state; kwargs...)

Copy-constructor: rebuild with selected fields replaced.
"""
function ColorFieldState(state::ColorFieldState;
    picker=state.picker,
    is_open=state.is_open,
    hex_editor=state.hex_editor
)
    return ColorFieldState(picker, is_open, hex_editor)
end

"""
    current_color(state::ColorFieldState) -> Vec4{Float32}

The RGBA color the field currently holds.
"""
current_color(state::ColorFieldState)::Vec4{Float32} = current_color(state.picker)
