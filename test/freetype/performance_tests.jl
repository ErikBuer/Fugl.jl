using Test
using Fugl.FreeType
using Fugl.FreeType.Abstraction
const FA = FreeType.Abstraction

# These guard the type-stability work in field_access.jl and the lazy `check_error` call sites.
# Reading one field of a face used to copy the whole 248-byte record, and every successful glyph
# load used to build its own failure message (formatting the font, which allocates two strings).
# Text layout calls these once per glyph per frame, so both showed up as steady allocation.

# Load by path rather than `findfont`: the abstraction tests run an `ft_done`/`ft_init` cycle,
# and this file should not depend on what that leaves the font search in.
face = FA.FTFont(joinpath(@__DIR__, "hack_regular.ttf"))

# Loops live inside functions: measuring an expression at global scope charges boxing of the
# globals it captures and hides what we are actually testing.
loop_units(f, n) = (t = zero(UInt16); for _ in 1:n; t += f.units_per_EM; end; t)
loop_descender(f, n) = (t = 0.0; for _ in 1:n; t += FA.descender(f); end; t)
loop_extent(f, n) = (t = 0.0f0; for _ in 1:n; t += FA.hadvance(FA.get_extent(f, 'A')); end; t)
loop_kerning(f, n) = (t = 0.0f0; for _ in 1:n; t += FA.kerning('A', 'V', f)[1]; end; t)
loop_extents(f, n) = (t = 0.0f0; for _ in 1:n; t += FA.hadvance(FA.extents(f, 'A', 32)); end; t)

allocations_per_call(f, n) = (f(face, 2); @allocated(f(face, n)) / n)

"""
    runtime_dispatches(f, argtypes)

Statements in `f`'s optimized IR that are dispatched at run time.

This is the machine-readable form of what `@code_warntype` shows a human: in optimized IR a
statically resolved call is an `:invoke`, so anything left as a `:call` to a generic function is
a dispatch the compiler could not resolve. Those are what make code slow *and* what `--trim`
rejects, so they are worth asserting on rather than eyeballing.
"""
function runtime_dispatches(f, argtypes)
    found = String[]
    for (code_info, _) in Base.code_typed(f, argtypes; optimize=true)
        for statement in code_info.code
            statement isa Expr && statement.head === :call || continue
            callee = statement.args[1]
            resolved = if callee isa GlobalRef && isdefined(callee.mod, callee.name)
                getfield(callee.mod, callee.name)
            elseif callee isa Function
                callee
            else
                nothing
            end
            # Intrinsics and builtins are emitted directly; they are not dispatches.
            resolved isa Core.IntrinsicFunction && continue
            resolved isa Core.Builtin && continue
            push!(found, string(statement))
        end
    end
    return found
end

@testset "no runtime dispatch on hot paths" begin
    for (f, argtypes) in [
        (FA.get_extent, (FTFont, Char)),
        (FA.internal_get_extent, (FTFont, Char)),
        (FA.kerning, (Char, Char, FTFont)),
        (FA.renderface, (FTFont, Char, Int)),
        (FA.extents, (FTFont, Char, Int)),
        (FA.glyphbitmap, (FreeType.FT_Bitmap,)),
        (FA.set_pixelsize, (FTFont, Int)),
        (FA.glyph_index, (FTFont, Char)),
        (FA.face_field, (FTFont, Val{:units_per_EM})),
    ]
        @test runtime_dispatches(f, argtypes) == String[]
    end
end

@testset "inferred return types" begin
    @test Base.infer_return_type(FA.get_extent, (FTFont, Char)) === FA.FontExtent{Float32}
    @test Base.infer_return_type(FA.kerning, (Char, Char, FTFont)) === Vec2f
    @test Base.infer_return_type(FA.glyph_index, (FTFont, Char)) === UInt64
    @test Base.infer_return_type(FA.renderface, (FTFont, Char, Int)) ===
          Tuple{Matrix{UInt8},FA.FontExtent{Float64}}
    @test Base.infer_return_type(FA.face_field, (FTFont, Val{:units_per_EM})) === UInt16
    @test Base.infer_return_type(FA.descender, (FTFont,)) === Float64
end

@testset "hot paths do not allocate" begin
    @test allocations_per_call(loop_units, 1000) == 0
    @test allocations_per_call(loop_descender, 1000) == 0
    @test allocations_per_call(loop_extent, 1000) == 0
    @test allocations_per_call(loop_kerning, 1000) == 0
    @test allocations_per_call(loop_extents, 1000) == 0
end

@testset "renderface allocates only its bitmap" begin
    bitmap, _ = FA.renderface(face, 'A', 32)
    loop_render(f, n) = (t = 0; for _ in 1:n; b, _ = FA.renderface(f, 'A', 32); t += length(b); end; t)
    per_call = allocations_per_call(loop_render, 500)
    # The returned matrix is the only thing that has to be allocated; allow for its array header.
    @test per_call < sizeof(bitmap) + 256
end

@testset "bottom-up bitmaps (negative pitch)" begin
    # `glyphbitmap` referenced an undefined `rbmpRec` on the negative-pitch path, so a bitmap
    # stored bottom-up threw UndefVarError. FreeType only produces negative pitch for some
    # sources, so build the bitmap by hand to reach the branch.
    rows, width = 3, 4
    # Rows in memory, top row last — which is what negative pitch means.
    memory = UInt8[
        31, 32, 33, 34,   # bottom row of the image
        21, 22, 23, 24,
        11, 12, 13, 14,   # top row of the image
    ]
    GC.@preserve memory begin
        bitmap = FreeType.FT_Bitmap(
            Cuint(rows), Cuint(width), Cint(-width), pointer(memory),
            Cushort(256), Cuchar(FreeType.FT_PIXEL_MODE_GRAY), Cuchar(0), Ptr{Cvoid}(C_NULL)
        )
        decoded = FA.glyphbitmap(bitmap)
        @test size(decoded) == (width, rows)
        # `glyphbitmap` turns each glyph row into a column, walking memory backwards from the last.
        @test decoded[:, 1] == UInt8[11, 12, 13, 14]
        @test decoded[:, 2] == UInt8[21, 22, 23, 24]
        @test decoded[:, 3] == UInt8[31, 32, 33, 34]
    end
end
