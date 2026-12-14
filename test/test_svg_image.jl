using Test
using Fugl

# An `.svg` drawn by `Image` (`src/components/image/svg_picture.jl`); reading and rasterizing it are
# tested in the `SVG` package.

@testset "Image of an .svg is measured at its declared size" begin
    path = tempname() * ".svg"
    write(path, """<svg xmlns="http://www.w3.org/2000/svg" width="24" height="12"><rect width="24" height="12"/></svg>""")
    @test Fugl.measure(Image(path)) == (24.0f0, 12.0f0)
    rm(path)
end
