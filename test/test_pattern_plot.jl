using Test
using Fugl
using Fugl: PatternElement, PatternState, PatternStyle, PatternPrimitive, Rectangle,
    collect_pattern_facets!, fit_pattern_projection, surface_light_direction

# A cell pinching into a null is not planar, and its two halves can face opposite ways. Culled whole
# on its diagonals' normal, this one was dropped although one half faces the camera — the background
# showed through the side of a lobe.
@testset "A twisted pattern cell keeps the half that faces the camera" begin
    element = PatternElement(Float32[30 30; 30 0];
        theta_range=(π / 2, π / 2 + π / 8), phi_range=(0, π / 8))
    projection = fit_pattern_projection(Rectangle(0.0f0, 0.0f0, 200.0f0, 200.0f0);
        azimuth=Float32(9π / 8), elevation=0.0f0)
    primitives = collect_pattern_facets!(PatternPrimitive[], element, projection,
        PatternState().camera, PatternStyle(show_cut_faces=false),
        surface_light_direction(projection), 0.0f0, 40.0f0,
        (0.0f0, Float32(π)), (0.0f0, 2.0f0 * Float32(π)))
    @test length(primitives) == 1
end
