using Test
using Fugl
using Fugl: Point2f, Vec4f, Rectangle

@testset "MeshPlotElement" begin
    vertices = Point2f[(0, 0), (2, 0), (2, 1), (0, 1)]
    faces = [(1, 2, 3), (1, 3, 4)]
    to_screen(x::Float32, y::Float32) = (10 * x, 10 * y)
    everything = Rectangle(0.0f0, 0.0f0, 2.0f0, 1.0f0)

    @testset "construction" begin
        @test_throws ArgumentError MeshPlotElement(vertices, [(1, 2, 5)])
        @test_throws ArgumentError MeshPlotElement(vertices, [(0, 1, 2)])
        @test_throws DimensionMismatch MeshPlotElement(vertices, faces; vertex_values=[1, 2])
        @test_throws DimensionMismatch MeshPlotElement(vertices, faces; face_values=[1, 2, 3])
        @test_throws ArgumentError MeshPlotElement(vertices, faces; face_values=[1, 2], vertex_values=[1, 2, 3, 4])
        mesh = MeshPlotElement(vertices, faces; vertex_values=[1, NaN, 5, 2], colormap=:plasma)
        @test mesh.value_range == (1.0f0, 5.0f0)
        @test mesh.vertices === vertices
        @test toggle_mute(mesh).muted
        @test VerticalColorbar(mesh).value_range == (1.0f0, 5.0f0)
        @test HorizontalColorbar(mesh).colormap == :plasma
    end

    @testset "bounds" begin
        @test Fugl.get_element_bounds(MeshPlotElement(push!(copy(vertices), Point2f(NaN, 9)), faces)) == (0, 2, 0, 1)
        @test all(isnan, Fugl.get_element_bounds(MeshPlotElement(Point2f[], NTuple{3,Int}[])))
    end

    @testset "fill" begin
        color(t) = Vec4f(Fugl.colormap_color(:viridis, t)..., 1)
        fill(mesh; bounds=everything, flat=false) = Fugl.mesh_fill(mesh, to_screen, bounds, flat)

        per_vertex = MeshPlotElement(vertices, faces; vertex_values=[0, 1, 2, 1])
        @test fill(per_vertex).colors[1:3] == [color(0), color(0.5), color(1)]
        @test all(≈(color(0.5)), fill(per_vertex; flat=true).colors)
        @test fill(MeshPlotElement(vertices, faces; face_values=[0, 1])).colors[[1, 4]] == [color(0), color(1)]

        # One NaN corner takes its whole triangle off the scale, and only that one.
        missing_corner = fill(MeshPlotElement(vertices, faces; vertex_values=[0, NaN, 2, 1]))
        @test all(==(Vec4f(1, 0, 1, 1)), missing_corner.colors[1:3])
        @test missing_corner.colors[4] == color(0)

        # Out of view, or with no place to be: left out.
        @test Fugl.triangle_count(fill(per_vertex; bounds=Rectangle(5.0f0, 5.0f0, 1.0f0, 1.0f0))) == 0
        broken = Point2f[(0, 0), (NaN, 0), (2, 1), (0, 1)]
        @test Fugl.triangle_count(fill(MeshPlotElement(broken, faces))) == 1
    end

    @testset "a shared edge is drawn once" begin
        batch = Fugl.mesh_edges(MeshPlotElement(vertices, faces; show_edges=true), to_screen, everything)
        @test length(batch.segment_starts) == 5
    end

    @testset "the cache key sees every vertex and face" begin
        many = [Point2f(i, i^2) for i in 1:20_000]
        many_faces = NTuple{3,Int32}[(i, i + 1, i + 2) for i in 1:19_998]
        key() = Fugl.plot_elements_hash([MeshPlotElement(many, many_faces)])
        before = key()
        @test key() == before
        many[4321] = Point2f(0, 0)
        moved = key()
        @test moved != before
        many_faces[1234] = (1, 2, 3)
        @test key() != moved
    end

    @testset "vector export and legend" begin
        mesh = MeshPlotElement(vertices, faces; face_values=[0, 1], show_edges=true, label="mesh")
        polygons(element) = count("<polygon", Fugl.render_svg(() -> Plot([element]); width=300.0f0, height=200.0f0))
        @test polygons(mesh) - polygons(toggle_mute(mesh)) == 2
        legend = Fugl.render_svg(() -> Legend([mesh]); width=200.0f0, height=60.0f0)
        @test count("<polygon", legend) == 8
    end
end
