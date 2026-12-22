module SVG

using ..Geometry: Point2f, dot, norm, normalize
using ColorTypes: RGBA
using ColorTypes.FixedPointNumbers: N0f8
using ..FreeType
using ..FreeType.Abstraction: FTFont
import ..XML

include("drawing.jl")
include("geometry.jl")
include("text.jl")
include("raster.jl")

export read_svg, rasterize_svg
export SvgDrawing, SvgShape, SvgText, SvgSubpath, SvgAffine
export SvgPaint, SvgColorPaint, SvgLinearGradient, SvgRadialGradient, SvgGradientStop, SvgClip

end
