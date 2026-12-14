using Test
using Fugl.SVG
using ColorTypes
using ColorTypes.FixedPointNumbers: N0f8
using GeometryBasics: Point2f

coverage(svg, n) = [Float32(p.alpha) for p in rasterize_svg(read_svg(svg), n, n)]

@testset "SVG" begin
    @testset "fill rules: an even-odd ring is hollow, a nonzero one is not" begin
        ring(rule) = """<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20">
            <path fill-rule="$rule" d="M2 2 H18 V18 H2 Z M6 6 H14 V14 H6 Z"/></svg>"""
        evenodd, nonzero = coverage(ring("evenodd"), 20), coverage(ring("nonzero"), 20)
        @test evenodd[10, 10] == 0 && evenodd[4, 4] ≈ 1
        @test nonzero[10, 10] ≈ 1
        @test sum(evenodd) ≈ 16^2 - 8^2 atol = 0.5
    end

    @testset "viewBox maps onto the declared size; arcs with run-together flags" begin
        # A circle of radius 5 in a 10-unit viewBox, drawn at 40 px: area π·20².
        svg = """<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 10 10">
            <path d="M0 5a5 5 0 105 5a5 5 0 01-5-5z" fill="none"/>
            <circle cx="5" cy="5" r="5"/></svg>"""
        @test sum(coverage(svg, 40)) ≈ π * 20^2 rtol = 0.01
        d = read_svg(svg)
        @test (d.width, d.height) == (40, 40)
        @test length(only(SVG.svg_path_subpaths("M0 5a5 5 0 105 5")).points) > 4
    end

    @testset "a translucent stroke covers its corners once" begin
        svg = """<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20">
            <polyline points="4,4 16,4 16,16" fill="none" stroke="black" stroke-width="2"
                stroke-opacity="0.5" stroke-linejoin="round"/></svg>"""
        c = coverage(svg, 20)
        @test maximum(c) ≈ 0.5 atol = 0.01
        @test c[4, 16] ≈ 0.5 atol = 0.01  # the corner, where two segments and a join overlap
    end

    @testset "style sheet, inheritance and use" begin
        svg = """<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="10" height="10">
            <style>.red { fill: #ff0000 }</style>
            <defs><rect id="r" width="4" height="4"/></defs>
            <g class="red"><use xlink:href="#r" x="5" y="5"/></g></svg>"""
        pixels = rasterize_svg(read_svg(svg), 10, 10)
        @test pixels[7, 7] == RGBA{N0f8}(1, 0, 0, 1)
        @test pixels[2, 2].alpha == 0
    end

    @testset "without a font, text is kept as words, placed; a size in mm is a size on paper" begin
        svg = """<svg xmlns="http://www.w3.org/2000/svg" width="20mm" height="10mm" viewBox="0 0 20 10">
            <g transform="translate(2 8)"><text font-size="4" text-anchor="end">gain stage</text></g></svg>"""
        d = read_svg(svg)
        @test d.physical_size && d.width ≈ 20 * 96 / 25.4
        @test isempty(d.shapes)
        t = only(d.texts)
        @test t.content == "gain stage" && t.anchor === :end
        @test t.anchor_point ≈ Point2f(2, 8) .* (96 / 25.4f0)
        @test t.size ≈ 4 * 96 / 25.4
        @test !read_svg("""<svg xmlns="http://www.w3.org/2000/svg" width="20px" height="10px"/>""").physical_size
    end
end
