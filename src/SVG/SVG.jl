module SVG

using GeometryBasics: Point2f
using ColorTypes: RGBA
using ColorTypes.FixedPointNumbers: N0f8
using ..FreeType
using ..FreeType.Abstraction: FTFont
import LinearAlgebra
import XML

include("drawing.jl")
include("geometry.jl")
include("text.jl")
include("raster.jl")

export read_svg, rasterize_svg
export SvgDrawing, SvgShape, SvgText, SvgSubpath, SvgAffine
export SvgPaint, SvgColorPaint, SvgLinearGradient, SvgRadialGradient, SvgGradientStop, SvgClip

end
