using Test
using Fugl
using Fugl: PatternElement, PatternState, PatternStyle, Plot3Primitive, Rectangle, PlacedPatternElement,
    SurfaceState, SurfaceStyle, pattern_plot_geometry, plot3_geometry, project_plot3_geometry!,
    plot3_triangle_count, fit_pattern_projection, surface_light_direction

const FULL_THETA = (0.0f0, Float32(π))
const FULL_PHI = (0.0f0, 2.0f0 * Float32(π))

# A cell pinching into a null is not planar, and its two halves can face opposite ways. Culled whole
# on its diagonals' normal, this one was dropped although one half faces the camera — the background
# showed through the side of a lobe.
@testset "A twisted pattern cell keeps the half that faces the camera" begin
    element = PatternElement(Float32[30 30; 30 0];
        theta_range=(π / 2, π / 2 + π / 8), phi_range=(0, π / 8))
    projection = fit_pattern_projection(Rectangle(0.0f0, 0.0f0, 200.0f0, 200.0f0);
        azimuth=Float32(9π / 8), elevation=0.0f0)
    geometry = pattern_plot_geometry(element, PatternState().camera, PatternStyle(show_cut_faces=false),
        (0.0f0, 40.0f0), FULL_THETA, FULL_PHI)
    @test plot3_triangle_count(geometry) == 2
    primitives = project_plot3_geometry!(Plot3Primitive[], geometry, projection,
        surface_light_direction(projection), 0.5f0)
    @test length(primitives) == 1
end

# One builder behind both: a placed pattern at the identity, one unit out at its limit, is the
# pattern plot's shell.
@testset "A pattern plot's shell is a placed pattern's" begin
    values = Float32[10 * cos(t)^2 for t in range(0, π / 2, length=9), p in range(0, 2π, length=13)]
    plotted = pattern_plot_geometry(PatternElement(values; theta_range=(0, π / 2)),
        PatternState().camera, PatternStyle(), (0.0f0, 10.0f0), FULL_THETA, FULL_PHI)
    placed = plot3_geometry(PlacedPatternElement(values; theta_range=(0, π / 2), r_min=0, r_max=10),
        SurfaceState(; show_mesh=false), SurfaceStyle())
    @test plot3_triangle_count(plotted) == plot3_triangle_count(placed) > 0
    @test all(isapprox.(plotted.positions, placed.positions; atol=1.0f-5))
    @test plotted.colors == placed.colors
end

@testset "The view limits drop samples, and the cut faces close what is left" begin
    values = ones(Float32, 19, 37)
    element = PatternElement(values)
    style = PatternStyle()
    whole = pattern_plot_geometry(element, PatternState().camera, style, (0.0f0, 1.0f0), FULL_THETA, FULL_PHI)
    upper = pattern_plot_geometry(element, PatternState().camera, style, (0.0f0, 1.0f0),
        (0.0f0, Float32(π) / 2), FULL_PHI)
    # A whole sphere has no rim; half of one has the equator, closed by a fan of one triangle a cell.
    @test plot3_triangle_count(whole) == 2 * 18 * 36
    @test plot3_triangle_count(upper) == 2 * 9 * 36 + 36
    @test all(point -> point[3] >= -1.0f-5, upper.positions)
end

@testset "A pattern plot exports" begin
    values = Float32[10 * cos(t)^2 for t in range(0, π, length=19), p in range(0, 2π, length=37)]
    view = PatternPlot([PatternElement(values)], PatternStyle(),
        PatternState(; r_min=0.0f0, r_max=10.0f0, auto_scale=false))
    svg = Fugl.render_svg(() -> view; width=300.0f0, height=300.0f0)
    @test occursin("<svg", svg)
    @test count("<polygon", svg) > 100
end
