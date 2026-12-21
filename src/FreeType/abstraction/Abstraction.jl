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

Deliberately *not* built in `__init__`: a program that loads fonts by path never needs the
search, and a scan at load time would read the disk in every program that loads Fugl.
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

"""
    platform_font_directories()::Vector{String}

The directories this platform keeps fonts in, those that exist: the user's first. What BaseDirs.jl's
`fonts(existent=true)` gave, which this replaces: BaseDirs reads every base directory in its
`__init__`, which `juliac --trim` cannot compile, and that fails a trimmed program before it starts.
"""
function platform_font_directories()::Vector{String}
    home = homedir()
    directories = @static if Sys.isapple()
        [joinpath(home, "Library", "Fonts"), "/Library/Fonts", "/System/Library/Fonts",
            "/System/Library/Fonts/Supplemental", "/Network/Library/Fonts"]
    elseif Sys.iswindows()
        system_root = get(ENV, "SystemRoot", get(ENV, "windir", "C:\\Windows"))
        local_app_data = get(ENV, "LOCALAPPDATA", joinpath(home, "AppData", "Local"))
        [joinpath(system_root, "Fonts"), joinpath(local_app_data, "Microsoft", "Windows", "Fonts")]
    else
        # The XDG base directories: a variable unset, empty or relative means its default.
        data_home = xdg_directories("XDG_DATA_HOME", [joinpath(home, ".local", "share")])
        data_dirs = xdg_directories("XDG_DATA_DIRS", ["/usr/local/share", "/usr/share"])
        unique!(String[joinpath(data_home[1], "fonts"); joinpath(home, ".fonts");
            [joinpath(directory, "fonts") for directory in data_dirs]])
    end
    return filter!(isdir, directories)
end

function xdg_directories(variable::String, default::Vector{String})::Vector{String}
    directories = filter(isabspath, split(get(ENV, variable, ""), ':'; keepempty=false))
    return isempty(directories) ? default : String.(directories)
end

function scan_fontpaths!()
    append!(valid_fontpaths, platform_font_directories())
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
