"""
    FreeType

FreeType.jl and FreeTypeAbstraction.jl merged into one module of Fugl.

Two layers, deliberately kept apart:

  - `FreeType` itself is the raw C binding layer — the `FT_*` types and functions generated from
    the FreeType headers (`capi.jl`, see Fugl's `gen/freetype/`). This is a drop-in replacement for the
    FreeType.jl package: same module name, same exported names.
  - [`FreeType.Abstraction`](@ref) is the Julia-level API — `FTFont`, `renderface`, `kerning`,
    `findfont` — previously the FreeTypeAbstraction.jl package.

They were merged because keeping them as two registered packages bought nothing here: the
abstraction was the only consumer of the bindings, and this application is the only consumer of
the abstraction. One module means one place to patch.

```julia
using Fugl.FreeType                  # FT_* bindings
using Fugl.FreeType.Abstraction      # FTFont, renderface, ...
```
"""
module FreeType

using FreeType2_jll
export FreeType2_jll

using CEnum

include("capi.jl")

include("abstraction/Abstraction.jl")

end # module
