# Must be set before the first font search (`fontpaths`, read once and kept) so `findfont` finds
# `hack_regular.ttf` in this directory. Fugl's `runtests.jl` sets it too, before anything searches.
ENV["FREETYPE_ABSTRACTION_FONT_PATH"] = @__DIR__

using Test

@testset "FreeType (C bindings)" begin
    include("capi_tests.jl")
end

@testset "FreeType.Abstraction" begin
    include("abstraction_tests.jl")
end

@testset "Type stability and allocations" begin
    include("performance_tests.jl")
end
