"""
    FreeType.Abstraction

The Julia-level font API over the raw [`FreeType`](@ref) bindings: load a face (`FTFont`,
`findfont`), rasterize a glyph (`renderface`), and measure it (`FontExtent`, `kerning`).

This was the FreeTypeAbstraction.jl package; it is a submodule now, and the names it exports are
unchanged.

The native library is initialized in this module's `__init__` (`ft_init`), which means it is *not*
initialized in contexts that skip module initializers — notably JuliaC static image generation.
Call into FreeType there and the process dies, so check [`initialized`](@ref) first rather than
guarding with `try`.
"""
module Abstraction

using ..FreeType
using GeometryBasics
using Base.Iterators: Repeated, repeated
import Base: /, *, ==, @lock
import Base.Broadcast: BroadcastStyle, Style, broadcasted
using GeometryBasics: StaticVector
using BaseDirs
import Mmap

include("types.jl")
include("field_access.jl")
include("findfonts.jl")
include("layout.jl")
include("rendering.jl")

export FTFont
export newface
export renderface
export FontExtent
export kerning
export findfont

const valid_fontpaths = String[]
const FONTPATHS_LOCK = ReentrantLock()
const fontpaths_scanned = Ref(false)

"""
    fontpaths()::Vector{String}

Directories searched by `findfont`, discovered on first use.

Deliberately *not* built in `__init__`: the scan goes through BaseDirs, which calls
`stacktrace()`, and that is unresolvable under `--trim`. Doing it lazily keeps `__init__`
trimmable, so a program that loads fonts by path never drags the font search into the image.
"""
function fontpaths()
    fontpaths_scanned[] && return valid_fontpaths
    @lock FONTPATHS_LOCK begin
        fontpaths_scanned[] && return valid_fontpaths
        scan_fontpaths!()
        fontpaths_scanned[] = true
    end
    return valid_fontpaths
end

function scan_fontpaths!()
    append!(valid_fontpaths, BaseDirs.fonts(existent=true))
    @static if Sys.isunix() && !Sys.isapple()
        i = firstindex(valid_fontpaths)
        while i <= length(valid_fontpaths)
            path = valid_fontpaths[i]
            if isdir(path)
                append!(valid_fontpaths, filter(isdir, readdir(path, join=true)))
            end
            i += 1
        end
    end
    # This method of finding fonts might not work for exotic platforms,
    # so we supply a way to help it with an environment variable.
    if haskey(ENV, "FREETYPE_ABSTRACTION_FONT_PATH")
        path = ENV["FREETYPE_ABSTRACTION_FONT_PATH"]
        isdir(path) || error("Path in environment variable FREETYPE_ABSTRACTION_FONT_PATH is not a valid directory!")
        push!(valid_fontpaths, path)
    end
    return valid_fontpaths
end

"""
    initialized()::Bool

Whether `FT_Init_FreeType` has run, i.e. whether it is safe to call into FreeType at all.

False when this module's `__init__` has not run — which is the case during JuliaC image
generation. A caller that might execute in such a context must check this instead of catching an
error: an unloaded FreeType segfaults rather than throwing.
"""
initialized()::Bool = FREE_FONT_LIBRARY[1] != C_NULL

function __init__()
    ft_init()
    atexit(ft_done)
    # Font-path discovery is deliberately absent here; see `fontpaths`.
    return nothing
end

include("precompile.jl")
_precompile_()

end # module Abstraction
