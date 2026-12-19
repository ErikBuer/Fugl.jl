using Test
using Fugl
using Fugl: Plot3Primitive, Rectangle, plot3_geometry, project_plot3_geometry!, plot3_triangle_count,
    fit_pattern_projection, surface_light_direction, plot3_coordinate_point, plot3_coordinate_vector,
    plot3_radial_map, resolve_plot3_axes, scatter3_world_points, vector3_tip, PLOT3_LENGTH_RADIUS,
    Point3f, Vec3f

const FULL_THETA = (0.0f0, Float32(π))
const FULL_PHI = (0.0f0, 2.0f0 * Float32(π))

# A cell pinching into a null is not planar, and its two halves can face opposite ways. Culled whole
# on its diagonals' normal, this one was dropped although one half faces the camera — the background
# showed through the side of a lobe.
@testset "A twisted pattern cell keeps the half that faces the camera" begin
    element = PatternElement(Float32[30 30; 30 0];
        theta_range=(π / 2, π / 2 + π / 8), phi_range=(0, π / 8), show_cut_faces=false)
    projection = fit_pattern_projection(Rectangle(0.0f0, 0.0f0, 200.0f0, 200.0f0);
        azimuth=Float32(9π / 8), elevation=0.0f0)
    state = spherical_state(; r_min=0, r_max=40, auto_scale=false)
    geometry = plot3_geometry(element, state, spherical_style())
    @test plot3_triangle_count(geometry) == 2
    primitives = project_plot3_geometry!(Plot3Primitive[], geometry, projection,
        surface_light_direction(projection), 0.5f0)
    @test length(primitives) == 1
end

# One element, one builder: on spherical axes the shell is read on the axes' scale; in a scene the
# same pattern with those limits of its own and `size=1` is the same shell.
@testset "A pattern on spherical axes is the pattern placed in a scene" begin
    values = Float32[10 * cos(t)^2 for t in range(0, π / 2, length=9), p in range(0, 2π, length=13)]
    on_axes = plot3_geometry(PatternElement(values; theta_range=(0, π / 2)),
        spherical_state(; r_min=0, r_max=10, auto_scale=false), spherical_style())
    placed = plot3_geometry(PatternElement(values; theta_range=(0, π / 2), r_min=0, r_max=10),
        Plot3State(; show_mesh=false), Plot3Style())
    @test plot3_triangle_count(on_axes) == plot3_triangle_count(placed) > 0
    @test all(isapprox.(on_axes.positions, placed.positions; atol=1.0f-5))
    @test on_axes.colors == placed.colors
end

@testset "The view limits drop samples, and the cut faces close what is left" begin
    element = PatternElement(ones(Float32, 19, 37))
    whole = plot3_geometry(element, spherical_state(; r_min=0, r_max=1, auto_scale=false), spherical_style())
    upper = plot3_geometry(element,
        spherical_state(; r_min=0, r_max=1, auto_scale=false, theta_limits=(0, π / 2)), spherical_style())
    # A whole sphere has no rim; half of one has the equator, closed by a fan of one triangle a cell.
    @test plot3_triangle_count(whole) == 2 * 18 * 36
    @test plot3_triangle_count(upper) == 2 * 9 * 36 + 36
    @test all(point -> point[3] >= -1.0f-5, upper.positions)
end

@testset "Auto-scaling follows the radial values given in the axes' own system" begin
    values = Float32[-20 + 30 * cos(t)^2 for t in range(0, π, length=19), p in range(0, 2π, length=37)]
    spherical = resolve_plot3_axes(SphericalAxes(), AbstractPlotElement[PatternElement(values)])
    @test (spherical.r_min, spherical.r_max) == (-20.0f0, 10.0f0)
    # A pattern reading its own limits is not followed.
    own = resolve_plot3_axes(SphericalAxes(), AbstractPlotElement[PatternElement(values; r_min=0, r_max=1),
        Scatter3Element([Point3f(5, 0, 0), Point3f(7, 1, 1)]; coords=:spherical)])
    @test (own.r_min, own.r_max) == (5.0f0, 7.0f0)
    cuts = AbstractPlotElement[Line3Element([Point3f(-3, 0, 1), Point3f(-30, 1, 2)]; coords=:cylindrical),
        Line3Element([Point3f(100, 0, 0)])]           # Cartesian: not a radial value
    cylindrical = resolve_plot3_axes(CylindricalAxes(), cuts)
    @test (cylindrical.r_min, cylindrical.r_max) == (-30.0f0, -3.0f0)
end

@testset "Coordinates: converted on the way in, the radius read on the scale in the axes' own system" begin
    @test plot3_coordinate_point(:spherical, (2, π / 2, 0), PLOT3_LENGTH_RADIUS) ≈ Point3f(2, 0, 0) atol = 1.0f-6
    @test plot3_coordinate_point(:spherical, (1, 0, 1), PLOT3_LENGTH_RADIUS) ≈ Point3f(0, 0, 1) atol = 1.0f-6
    @test plot3_coordinate_point(:cylindrical, (2, π / 2, 5), PLOT3_LENGTH_RADIUS) ≈ Point3f(0, 2, 5) atol = 1.0f-6
    @test_throws ArgumentError Scatter3Element([Point3f(1, 0, 0)]; coords=:polar)

    # On spherical axes from -20 to 10, a point at 10 is on the shell and one at -20 at the origin;
    # on box axes the same point is ten units out.
    axes = SphericalAxes(; r_min=-20, r_max=10, auto_scale=false)
    cloud = Scatter3Element([Point3f(10, π / 2, π / 2), Point3f(-20, 1, 1), Point3f(-5, 0, 0)]; coords=:spherical)
    on_axes = scatter3_world_points(cloud, plot3_radial_map(axes, :spherical))
    @test on_axes[1] ≈ Point3f(0, 1, 0) atol = 1.0f-6
    @test on_axes[2] ≈ Point3f(0, 0, 0) atol = 1.0f-6
    @test on_axes[3] ≈ Point3f(0, 0, 0.5) atol = 1.0f-6
    @test scatter3_world_points(cloud, plot3_radial_map(BoxAxes(), :spherical))[1] ≈ Point3f(0, 10, 0) atol = 1.0f-5
    # Cylindrical points are lengths on spherical axes: only their own system is read on the scale.
    @test plot3_radial_map(axes, :cylindrical) == PLOT3_LENGTH_RADIUS

    # A vector in spherical components is in the local basis at its origin: θ̂ at the equator
    # facing +x points down.
    @test plot3_coordinate_vector(:spherical, (1, π / 2, 0), (0, 1, 0)) ≈ Vec3f(0, 0, -1) atol = 1.0f-6
    @test plot3_coordinate_vector(:cylindrical, (1, π / 2, 0), (1, 0, 0)) ≈ Vec3f(0, 1, 0) atol = 1.0f-6
    arrow = Vector3Element([Point3f(1, π / 2, 0)], [Point3f(0, 0, 2)]; coords=:spherical)
    @test vector3_tip(arrow, 1) ≈ Point3f(1, 2, 0) atol = 1.0f-6        # φ̂ at +x is +y
end

@testset "A spherical plot exports, with the rest of a scene in it" begin
    values = Float32[10 * cos(t)^2 for t in range(0, π, length=19), p in range(0, 2π, length=37)]
    elements = AbstractPlotElement[PatternElement(values),
        Scatter3Element([Point3f(10, 0, 0)]; coords=:spherical),
        PatternElement(values; frame=Frame3(; pitch=0.5), alpha=0.5)]
    view = SphericalPlot(elements, spherical_style(; label="dBi"),
        spherical_state(; r_min=0.0f0, r_max=10.0f0, auto_scale=false))
    svg = Fugl.render_svg(() -> view; width=300.0f0, height=300.0f0)
    @test occursin("<svg", svg)
    @test count("<polygon", svg) > 100
    @test occursin("dBi", svg)
end

@testset "A cylindrical plot exports" begin
    phi = range(0, 2π, length=91)
    cuts = AbstractPlotElement[Line3Element([Point3f(10log10(max(cos(p)^2, 1e-3)), p, f) for p in phi];
        coords=:cylindrical) for f in 1:4]
    view = CylindricalPlot(cuts, cylindrical_style(; label="dB", z_label="GHz"),
        cylindrical_state(; r_min=-30, r_max=0, auto_scale=false))
    svg = Fugl.render_svg(() -> view; width=300.0f0, height=300.0f0)
    @test occursin("<svg", svg)
    @test occursin("GHz", svg)
    @test occursin("dB", svg)
end
