# FreeType

FreeType.jl and FreeTypeAbstraction.jl merged into one module, `Fugl.FreeType`, part of Fugl
(it was a package of its own beside Fugl until Fugl went back to its own repository).

Two layers, kept apart:

| Module | What it is | Was |
|---|---|---|
| `FreeType` | Raw C bindings — the `FT_*` types and functions | FreeType.jl |
| `FreeType.Abstraction` | Julia font API — `FTFont`, `renderface`, `kerning`, `findfont` | FreeTypeAbstraction.jl |

```julia
using Fugl.FreeType                 # FT_* bindings
using Fugl.FreeType.Abstraction     # FTFont, renderface, findfont, ...
```

Both modules keep the names they had upstream, so upstream code ports by changing the `using`
lines only. Being a submodule, it does not shadow the registered FreeType.jl.

## Layout

```
src/FreeType/FreeType.jl     the module: the two layers
src/FreeType/capi.jl         generated C bindings (the body of the FreeType module)
src/FreeType/abstraction/    the abstraction layer
gen/freetype/                Clang.jl generator for capi.jl — regenerate, do not hand-edit
test/freetype/capi_tests.jl  bindings tests
test/freetype/abstraction_tests.jl  abstraction tests
test/freetype/render_*.jl    manual demos (need Cairo/Images and a font download; not in the suite)
```

## Initialization

`FT_Init_FreeType` runs from `Abstraction.__init__`. Contexts that skip module initializers —
JuliaC static image generation, most importantly — leave the library unloaded, and calling into
it there **segfaults rather than throwing**, so it cannot be guarded with `try`. Check
`FreeType.Abstraction.initialized()` first. Fugl does this in `Fugl.freetype_initialized`.

## Type stability

The hot paths — `renderface`, `get_extent`, `kerning`, `extents`, and scalar property access on a
font — are allocation-free, and `test/freetype/performance_tests.jl` keeps them that way. Two things get
this wrong easily, so watch for them when editing:

- **Reading a field from a C record.** `unsafe_load` on a face pointer copies the whole 248-byte
  record to read one field. Use `face_field` / `glyph_field` / `record_field` (`field_access.jl`),
  which load only the field asked for. `getproperty` on an `FTFont` is `@inline` so a literal
  field name folds into a single typed load; dropping that annotation reintroduces an allocation
  per access.
- **Eagerly built error messages.** `check_error(err, "...")` interpolates its message before it
  is called, on success as much as on failure — and interpolating a font formats its family and
  style names. Guard it: `err == 0 || check_error(err, "...")`.

`FunctionWrappers` is not used here and has nothing to wrap: no type in this package stores a
callback. (Fugl does use it, for callbacks held in view structs.)

`test/freetype/performance_tests.jl` asserts three things, in increasing strength: inferred return types,
zero runtime dispatch in the optimized IR (the machine-readable form of `@code_warntype`), and
zero allocations per call.

## `--trim=safe`

The path-based API trims. A program that does

```julia
face = FreeType.Abstraction.FTFont(path)
bitmap, extent = FreeType.Abstraction.renderface(face, 'A', 32)
```

compiles under `--trim=safe` and links to a ~2.9 MB executable. Two things had to change for
that, and both are easy to undo by accident:

- `__init__` must not discover font paths. `BaseDirs.fonts()` calls `stacktrace()`, which pulls
  in the stack-trace and IR-display machinery and is unresolvable under trim. Discovery is lazy,
  in `fontpaths`.
- `newface_mmapped` must not use `open(f, path, mode) do ... end`; that form goes through a
  varargs method the verifier cannot resolve.

**`findfont` does not trim** — it calls `fontpaths` and so reaches BaseDirs. Load fonts by path
in code that has to be trimmable. Removing the BaseDirs dependency (implementing the platform
font directories directly) would lift this.

Licensing for both upstream projects is in `License.md`.
