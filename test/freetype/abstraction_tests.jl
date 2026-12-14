# The font search path is set in runtests.jl, before the package loads.
using Fugl.FreeType
using Fugl.FreeType.Abstraction
using GeometryBasics
using GeometryBasics: Vec2f
const FA = FreeType.Abstraction
using Test

@testset "init and done" begin
    @test_throws ErrorException FA.ft_init()
    @test FA.ft_done()
    @test_throws ErrorException FA.ft_done()
    @test FA.ft_init()
end

face = FA.findfont("hack")

@testset "basics" begin
    @test :size in propertynames(face)
    @test repr(face) == "FTFont (family = Hack, style = Regular)"
    @test Broadcast.broadcastable(face)[] == face

    @test FA.ascender(face) isa Real
    @test FA.descender(face) isa Real

    FA.set_pixelsize(face, 64) # should be the default
    img, extent = FA.renderface(face, 'C', 64)
    @test size(img) == (30, 49)
    @test typeof(img) == Array{UInt8,2}

    @test FA.hadvance(extent) == 39
    @test FA.vadvance(extent) == 62
    @test FA.inkheight(extent) == 49
    @test FA.hbearing_ori_to_left(extent) == 4
    @test FA.hbearing_ori_to_top(extent) == 48
    @test FA.leftinkbound(extent) == 4
    @test FA.rightinkbound(extent) == 34
    @test FA.bottominkbound(extent) == -1
    @test FA.topinkbound(extent) == 48
    @test FA.inkboundingbox(extent) == HyperRectangle{2, Float32}(Float32[4.0, -1.0], Float32[30.0, 49.0])
    @test_broken FA.height_insensitive_boundingbox(extent, face) == HyperRectangle{2, Float32}(Float32[4.0, 64 * -0.23583984], Float32[30.0, 64 * 1.2006836])
end

@testset "ways to access glyphs" begin
    i = FA.glyph_index(face, 'A')
    @test FA.glyph_index(face, i) == i
    @test FA.glyph_index(face, "A") == i
end

# Find fonts
# these fonts should be available on all platforms:

# debug travis... does it even have fonts?
fontpaths = FA.fontpaths()

isempty(fontpaths) && println("OS doesn't have any font folder")

if Sys.islinux()
    fonts = ["dejavu sans"]
    # apple on gh-actions doesn't seem to have any fonts...
elseif Sys.isapple()
    fonts = []
else # windows have some more fonts installed per default
    fonts = [
        "Times New Roman",
        "Arial",
        "Comic Sans MS",
        "Impact",
        "Tahoma",
        "Trebuchet MS",
        "Verdana",
        "Courier New",
    ]
end

@testset "finding fonts" begin
    valid_fontpaths = filter(x -> x != @__DIR__, FA.valid_fontpaths)
    empty!(FA.valid_fontpaths)
    append!(FA.valid_fontpaths, valid_fontpaths)
    for font in fonts
        @testset "finding $font" begin
            @test findfont(font) !== nothing
        end
    end
    @testset "find in additional dir" begin
        @test findfont("Hack") === nothing
        @test findfont("Hack", additional_fonts = @__DIR__) !== nothing
    end
end

@testset "loading lots of fonts" begin
    for i = 1:10, font in fonts
        @time findfont(font)
    end
    @test true
end

@testset "Font extent" begin
    f1 = FontExtent(Vec2f(1, 2), Vec2f(3, 4), Vec2f(5, 6), Vec2f(7, 8))
    f2 = FA.broadcasted(x -> 2 * x, f1)
    @test f2 == FontExtent(Vec2f(2, 4), Vec2f(6, 8), Vec2f(10, 12), Vec2f(14, 16))
    f3 = FA.broadcasted(*, f1, Vec2f(2, 3))
    @test f3 == FontExtent(Vec2f(2, 4), Vec2f(9, 12), Vec2f(10, 18), Vec2f(14, 24))
end

@testset "Boundingbox" begin
    for glyph in ('a', FA.glyph_index(face, 'a'), "a")
        bb, extent = FA.metrics_bb(glyph, face, 64)
        bb2 = FA.boundingbox(glyph, face, 64)
        @test bb == bb2
        w = GeometryBasics.widths(bb2)
        @test w == FA.glyph_ink_size(glyph, face, 64)
    end
end

@testset "Unicode in path" begin
    mktempdir() do dir
        path = joinpath(dir, "𝓜𝔂 𝔽𝕒𝕟𝕔𝕪 𝐅𝐨𝐧𝐭 🅵🅸🅻🅴.ttf")
        cp(joinpath(@__DIR__, "hack_regular.ttf"), path)
        f = FA.FTFont(path)
        @test repr(f) == "FTFont (family = Hack, style = Regular)"
    end
end

@testset "Thread safety" begin
    mktempdir() do dir
        n = 100
        fontfiles = map(1:n) do i
            p = joinpath(dir, "hack_regular_$i.ttf")
            cp(joinpath(@__DIR__, "hack_regular.ttf"), p)
            p
        end
        Threads.@threads for f in fontfiles
            fo = FA.FTFont(f)
            Threads.@threads for i in 1:100
                g = FA.load_glyph(fo, i)
                g = FA.loadglyph(fo, i, 64)
                FA.renderface(fo, i, 16)
            end
        end
    end
end
