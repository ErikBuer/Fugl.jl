"""
The font a formula is measured in. The layout asks it three things, all per em:

- `glyph_extent(font, c)` → `(advance, ascent, descent)`: how far the pen moves, how far the ink
  reaches above the baseline, and how far below it (positive downwards);
- `has_glyph(font, c)`: whether the font draws `c` — a font without the mathematical alphabets
  then gets the plain letter;
- `math_constants(font)`: the axis, the x-height and the rule thickness (`MathConstants`).

The module draws nothing and knows no font format: Fugl answers these from FreeType, the tests
from `ApproximateMathFont`.
"""
abstract type MathFont end

function glyph_extent end

has_glyph(::MathFont, ::Char)::Bool = true

"""
The few numbers the layout takes from its font, in em: the math axis (where a fraction's rule and
the middle of `+` sit), the x-height, and the thickness of a fraction's rule.
"""
struct MathConstants
    axis_height::Float32
    x_height::Float32
    rule_thickness::Float32
end

"""
A font's constants, read off its glyphs: the axis halfway up `+`, the x-height at the top of
`x`. Those are what TeX's own font parameters say for Computer Modern, and they hold for any
font that draws the two.
"""
function math_constants(font::MathFont)::MathConstants
    _, plus_top, plus_bottom = glyph_extent(font, '+')
    _, x_top, _ = glyph_extent(font, 'x')
    axis = plus_top > 0 ? (plus_top - plus_bottom) / 2 : 0.25f0
    x_height = x_top > 0 ? x_top : 0.45f0
    return MathConstants(Float32(axis), Float32(x_height), 0.06f0)
end

"""
A font of fixed proportions, for laying out a formula with no font at hand: every glyph half an
em wide and 0.7 em tall, delimiters and descending letters reaching below the baseline.
"""
struct ApproximateMathFont <: MathFont end

function glyph_extent(::ApproximateMathFont, c::Char)::NTuple{3,Float32}
    c == ' ' && return (0.25f0, 0.0f0, 0.0f0)
    c in ('(', ')', '[', ']', '{', '}', '|', '‖', '⟨', '⟩') && return (0.4f0, 0.75f0, 0.25f0)
    c in ('g', 'j', 'p', 'q', 'y') && return (0.5f0, 0.45f0, 0.2f0)
    c == 'x' && return (0.5f0, 0.45f0, 0.0f0)
    c == '+' && return (0.75f0, 0.6f0, -0.1f0)
    c in ('∑', '∏', '∫') && return (0.9f0, 0.75f0, 0.25f0)
    return (0.5f0, 0.7f0, 0.0f0)
end

math_constants(::ApproximateMathFont) = MathConstants(0.25f0, 0.45f0, 0.05f0)
