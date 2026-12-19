"""
    Fugl.Math

LaTeX mathematics: `parse_latex` reads a formula into a tree of `MathNode`s, and `layout_math` sets
it as TeX would — atoms spaced by class, scripts, fractions and radicals placed by The TeXbook's
rules, delimiters grown to what they enclose — into a `MathBox`: glyphs, rules and strokes in em,
from the formula's left end on its baseline, y down.

The module knows nothing of views or drawing, and no font format: it measures through a
`MathFont` (`glyph_extent`, `has_glyph`, `math_constants`), which Fugl answers from FreeType. The
stretchy pieces — radical signs, tall brackets and braces, accents — are strokes, not glyphs from a
font's extensible assemblies, so any font with ordinary glyphs will do and a vector export draws
them as paths.
"""
module Math

export parse_latex, layout_math, MathFont, MathBox, MathGlyph, MathRule, MathStroke, MathConstants

include("nodes.jl")
include("symbols.jl")
include("parser.jl")
include("metrics.jl")
include("layout.jl")

end
