using Test
using Fugl
using Fugl: Point2f, Vec4f, Rectangle

@testset "VectorPlotElement" begin
    origins = Point2f[(0, 0), (1, 1)]
    vectors = Point2f[(3, 4), (0, -1)]
    to_screen(x::Float32, y::Float32) = (10 * x, 100 - 10 * y)
    view = Rectangle(0.0f0, 0.0f0, 10.0f0, 10.0f0)
    arrows(element; bounds=view, softness=0.0f0) = Fugl.vector_arrows(element, to_screen, bounds, softness)

    @testset "construction and bounds" begin
        @test_throws DimensionMismatch VectorPlotElement(origins, vectors[1:1])
        element = VectorPlotElement(origins, vectors; scale=2)
        @test element.value_range == (1.0f0, 5.0f0)       # lengths, before scale
        @test element.origins === origins
        @test Fugl.get_element_bounds(element) == (0, 6, -1, 8)
        @test all(isnan, Fugl.get_element_bounds(VectorPlotElement(Point2f[], Point2f[])))
        @test toggle_hover(toggle_mute(element)).muted
        @test VerticalColorbar(element).value_range == (1.0f0, 5.0f0)
    end

    @testset "arrows" begin
        shafts, heads = arrows(VectorPlotElement(origins[1:1], vectors[1:1]; head_size=10))
        # 50 points long: the shaft stops 10 short of the tip, where the head begins.
        @test shafts.points ≈ [Point2f(0, 100), Point2f(24, 68)]
        @test heads.positions[1] ≈ Point2f(30, 60)

        # Shorter than its head: all head, no longer than itself.
        shafts, heads = arrows(VectorPlotElement(origins[1:1], vectors[1:1]; scale=0.1, head_size=10))
        @test isempty(shafts.points)
        @test (heads.positions[2] + heads.positions[3]) / 2 ≈ Point2f(0, 100)

        nothing_to_draw = VectorPlotElement(Point2f[(0, 0), (NaN, 0)], Point2f[(0, 0), (1, 1)])
        @test Fugl.triangle_count(arrows(nothing_to_draw)[2]) == 0
        away = Rectangle(50.0f0, 50.0f0, 1.0f0, 1.0f0)
        @test Fugl.triangle_count(arrows(VectorPlotElement(origins, vectors); bounds=away)[2]) == 0

        # On screen a head's edge fades: solid inside, clear at the outer rim, and nothing between.
        soft = arrows(VectorPlotElement(origins[1:1], vectors[1:1]); softness=1.0f0)[2]
        @test Fugl.triangle_count(soft) == 7
        @test extrema(color[4] for color in soft.colors) == (0.0f0, 1.0f0)
    end

    @testset "colour by magnitude" begin
        colors = arrows(VectorPlotElement(origins, vectors; color_by_magnitude=true))[2].colors
        @test colors[1] == Vec4f(Fugl.colormap_color(:viridis, 1)..., 1)
        @test colors[4] == Vec4f(Fugl.colormap_color(:viridis, 0)..., 1)
    end

    @testset "vector export and legend" begin
        element = VectorPlotElement(origins, vectors; label="field")
        polygons(e) = count("<polygon", Fugl.render_svg(() -> Plot([e]); width=300.0f0, height=200.0f0))
        @test polygons(element) - polygons(toggle_mute(element)) == 2
        legend = Fugl.render_svg(() -> Legend([element]); width=200.0f0, height=60.0f0)
        @test count("<polygon", legend) == 1
    end
end
