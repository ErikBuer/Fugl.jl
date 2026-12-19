using Test
using Fugl
using Fugl: Frame3, IDENTITY_FRAME, frame_point, frame_direction, Mesh3Element, PlacedPatternElement,
    Plot3Geometry, Plot3Primitive, SurfacePlot, SurfaceState, SurfaceStyle, Rectangle,
    plot3_geometry, plot3_geometry_key, plot3_content_hash, push_plot3_triangle!,
    project_plot3_geometry!, fit_surface_projection, surface_light_direction, plot3_value_range,
    get_element_bounds, Vec4, Scatter3Element, Line3Element, Vector3Element
using GeometryBasics: Point3f

approx(a, b) = all(isapprox.(Tuple(a), Tuple(b); atol=1e-5))

@testset "Frame3" begin
    # Yaw turns +x toward +y, pitch raises the nose, roll lowers the right side (−y).
    @test approx(frame_direction(Frame3(; yaw=π / 2), (1, 0, 0)), (0, 1, 0))
    @test approx(frame_direction(Frame3(; pitch=π / 2), (1, 0, 0)), (0, 0, 1))
    @test approx(frame_direction(Frame3(; roll=π / 2), (0, -1, 0)), (0, 0, -1))

    vehicle = Frame3(; position=(10, 0, 0), yaw=π / 2)
    mount = Frame3(; position=(1, 0, 2))
    # The mount is 1 m ahead of the vehicle's centre: ahead is +y once the vehicle has turned.
    @test approx(frame_point(vehicle * mount, (0, 0, 0)), (10, 1, 2))
    @test approx(frame_point(IDENTITY_FRAME, (1, 2, 3)), (1, 2, 3))
end

@testset "Points, lines and arrows are placed by their frame" begin
    frame = Frame3(; position=(10, 0, 1), yaw=π / 2)
    scatter = Scatter3Element([Point3f(1, 0, 0)]; frame=frame)
    @test approx(Fugl.scatter3_world_points(scatter)[1], (10, 1, 1))
    line = Line3Element([Point3f(0, 0, 0), Point3f(2, 0, 0)]; frame=frame)
    low_x, high_x, low_y, high_y = get_element_bounds(line)
    @test approx((high_y, low_y), (2, 0))       # forward is +y once yawed
    @test plot3_value_range(line) == (1.0f0, 1.0f0)
    # A vector is turned, not moved: its origin goes with the frame, its tip one unit along +y.
    arrow = Vector3Element([Point3f(0, 0, 0)], [Point3f(1, 0, 0)]; frame=frame, scale=2)
    @test approx(Fugl.vector3_origin(arrow, 1), (10, 0, 1))
    @test approx(Fugl.vector3_tip(arrow, 1), (10, 2, 1))
    @test Vector3Element(arrow; width=3).frame == frame
    # The identity frame copies nothing.
    plain = Line3Element([Point3f(0, 0, 0)])
    @test Fugl.line3_world_points(plain) === plain.points
end

@testset "A mesh is placed by its frame" begin
    vertices = Point3f[(0, 0, 0), (1, 0, 0), (0, 1, 0)]
    mesh = Mesh3Element(vertices, [(1, 2, 3)]; frame=Frame3(; position=(5, 0, 2)))
    @test get_element_bounds(mesh) == (5.0f0, 6.0f0, 0.0f0, 1.0f0)
    @test plot3_value_range(mesh) == (2.0f0, 2.0f0)
    geometry = plot3_geometry(mesh, SurfaceState(), SurfaceStyle())
    @test geometry.positions[1] == Point3f(5, 0, 2)
end

@testset "A placed pattern" begin
    values = fill(0.0f0, 19, 37)              # an isotropic hemisphere at the outer limit
    pattern = PlacedPatternElement(values; theta_range=(0, π / 2), size=2, r_min=-10, r_max=0,
        frame=Frame3(; position=(0, 0, 1)))
    low_x, high_x, _, _ = get_element_bounds(pattern)
    @test isapprox(low_x, -2; atol=1e-4) && isapprox(high_x, 2; atol=1e-4)
    @test all(isapprox.(plot3_value_range(pattern), (1, 3); atol=1e-4))

    geometry = plot3_geometry(pattern, SurfaceState(; show_mesh=false), SurfaceStyle())
    shell = 2 * 18 * 36
    # The open rim at θ = π/2 is closed by a fan of one triangle per φ step.
    @test length(geometry.colors) == shell + 36
    @test all(geometry.cull)
end

@testset "Geometry is keyed by content, not identity" begin
    values = rand(Float32, 40, 40)
    a = PlacedPatternElement(values)
    b = PlacedPatternElement(copy(values))
    state, style = SurfaceState(), SurfaceStyle()
    @test plot3_geometry_key(a, state, style) == plot3_geometry_key(b, state, style)
    # A change anywhere is seen — `Base.hash` on an array samples only a few entries.
    changed = copy(values)
    changed[17, 23] += 1
    @test plot3_content_hash(PlacedPatternElement(changed)) != plot3_content_hash(a)
    # The camera is not part of it.
    @test plot3_geometry_key(a, SurfaceState(; azimuth=1.0f0), style) == plot3_geometry_key(a, state, style)
end

@testset "The CPU projection culls by winding" begin
    geometry = Plot3Geometry()
    color = Vec4{Float32}(1, 0, 0, 1)
    # Wound counter-clockwise seen from +z, so its front faces up.
    push_plot3_triangle!(geometry, (0, 0, 0), (1, 0, 0), (0, 1, 0), color, true)
    area = Rectangle(0.0f0, 0.0f0, 200.0f0, 200.0f0)
    ranges = (x_range=(0.0f0, 1.0f0), y_range=(0.0f0, 1.0f0), z_range=(-1.0f0, 1.0f0))
    from_above = fit_surface_projection(area; azimuth=0.0f0, elevation=0.8f0, ranges...)
    from_below = fit_surface_projection(area; azimuth=0.0f0, elevation=-0.8f0, ranges...)
    count(projection) = length(project_plot3_geometry!(Plot3Primitive[], geometry, projection,
        surface_light_direction(projection), 0.5f0))
    @test count(from_above) == 1
    @test count(from_below) == 0
end

@testset "A scene exports without a GL context" begin
    vertices = Point3f[(0, 0, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)]
    faces = [(1, 3, 2), (1, 2, 4), (1, 4, 3), (2, 3, 4)]
    elements = [
        Mesh3Element(vertices, faces; cull_back_faces=true),
        PlacedPatternElement(rand(Float32, 10, 20); frame=Frame3(; position=(0, 0, 1)), size=0.5),
    ]
    ui() = SurfacePlot(elements, SurfaceStyle(), SurfaceState(; equal_axes=true))
    @test (render_headless(ui; width=400.0f0, height=300.0f0); true)
    svg = render_svg(ui; width=400.0f0, height=300.0f0)
    @test occursin("<polygon", svg) || occursin("<path", svg)
    pdf = render_pdf(ui; width=400.0f0, height=300.0f0)
    @test startswith(String(pdf[1:5]), "%PDF")
end

"""
A UV sphere of `2 n_theta n_phi` triangles, wound outward.
"""
function sphere_mesh(n_theta, n_phi)
    vertices = Point3f[]
    faces = NTuple{3,Int}[]
    for i in 0:n_theta, j in 0:n_phi
        theta, phi = π * i / n_theta, 2π * j / n_phi
        push!(vertices, Point3f(sin(theta) * cos(phi), sin(theta) * sin(phi), cos(theta)))
    end
    index(i, j) = i * (n_phi + 1) + j + 1
    for i in 0:(n_theta-1), j in 0:(n_phi-1)
        push!(faces, (index(i, j), index(i + 1, j), index(i + 1, j + 1)),
            (index(i + 1, j + 1), index(i, j + 1), index(i, j)))
    end
    return Mesh3Element(vertices, faces; cull_back_faces=true, show_edges=true)
end

@testset "Decimation lands near its target and keeps the shape" begin
    geometry = plot3_geometry(sphere_mesh(100, 100), SurfaceState(; show_mesh=true), SurfaceStyle())
    @test length(geometry.colors) == 20_000
    reduced = Fugl.decimate_plot3_geometry(geometry, 2_000)
    kept = length(reduced.colors)
    @test 1_000 <= kept <= 2_000
    # Every corner is still on (near) the unit sphere, and the edges came along with their triangles.
    @test all(point -> 0.9 <= sqrt(sum(abs2, point)) <= 1.01, reduced.positions)
    @test length(reduced.edge_anchors) == 3 * kept
    @test issorted(reduced.edge_anchors)
    # Under the target it is left alone.
    @test Fugl.decimate_plot3_geometry(geometry, 30_000) === geometry
end

@testset "An export over the triangle budget is reduced, with a warning" begin
    mesh = sphere_mesh(60, 60)                  # 7 200 triangles
    ui() = SurfacePlot([mesh], SurfaceStyle(), SurfaceState(; equal_axes=true))
    full = render_svg(ui; width=400.0f0, height=300.0f0)
    budget = Fugl.PLOT3_VECTOR_TRIANGLE_BUDGET[]
    Fugl.PLOT3_VECTOR_TRIANGLE_BUDGET[] = 1_000
    try
        reduced = @test_logs (:warn, r"export budget") match_mode = :any render_svg(ui; width=400.0f0, height=300.0f0)
        @test length(reduced) < length(full) / 3
    finally
        Fugl.PLOT3_VECTOR_TRIANGLE_BUDGET[] = budget
    end
end

@testset "The export budget spares small elements" begin
    vertices = Point3f[(0, 0, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)]
    small = Mesh3Element(vertices, [(1, 3, 2), (1, 2, 4), (1, 4, 3), (2, 3, 4)])
    large = sphere_mesh(60, 60)                 # 7 200 triangles
    state, style = SurfaceState(; show_mesh=false), SurfaceStyle()
    budget = Fugl.PLOT3_VECTOR_TRIANGLE_BUDGET[]
    Fugl.PLOT3_VECTOR_TRIANGLE_BUDGET[] = 1_004
    try
        cap = @test_logs (:warn,) Fugl.plot3_vector_cap([small, large], state, style)
        # The 4-facet model keeps all of them; the sphere gets the rest.
        @test cap == 1_000
    finally
        Fugl.PLOT3_VECTOR_TRIANGLE_BUDGET[] = budget
    end
    @test Fugl.plot3_vector_cap([small, large], state, style) == typemax(Int)
end

@testset "A surface's geometry" begin
    z = Float32[x + y for x in 1:5, y in 1:4]
    z[3, 2] = NaN                              # a gap: the four cells around it are dropped
    surface = Fugl.SurfaceElement(z; x_range=(0, 4), y_range=(0, 3))
    geometry = plot3_geometry(surface, SurfaceState(; show_mesh=true), SurfaceStyle())
    cells = 4 * 3 - 4
    @test length(geometry.colors) == 2 * cells
    @test length(geometry.edge_anchors) == 4 * cells
    @test !any(geometry.cull)                  # a height field has no inside
    @test geometry.positions[1] == Point3f(0, 0, 2)
end

@testset "Translucent triangles are ordered far to near" begin
    projection = fit_surface_projection(Rectangle(0.0f0, 0.0f0, 200.0f0, 200.0f0);
        azimuth=0.0f0, elevation=Float32(π / 2 - 0.01), zoom=1.0f0, z_aspect=1.0f0,
        x_range=(0.0f0, 1.0f0), y_range=(0.0f0, 1.0f0), z_range=(0.0f0, 1.0f0))
    # Seen from above: the higher, the nearer.
    centers = Point3f[(0.5, 0.5, 0.9), (0.5, 0.5, 0.1), (0.5, 0.5, NaN), (0.5, 0.5, 0.5)]
    @test Fugl.plot3_translucent_order(centers, projection) == [3, 2, 4, 1]
    @test Fugl.plot3_translucent_depths(centers, projection)[3] == -Inf32
    # A primitive goes after the triangles farther than it, an element's edges after its nearest.
    events = Fugl.plot3_translucent_events(Float32[1, 2, 3, 4], Float32[2.5, 0], [(7, 3.0f0)])
    @test events == [(0, 1, 2), (2, 1, 1), (3, 2, 7)]
    @test Fugl.plot3_triangle_faces([2, 1]) ==
          [Fugl.NgonFace{3,UInt32}((3, 4, 5)), Fugl.NgonFace{3,UInt32}((0, 1, 2))]
end

@testset "A placed pattern's alpha reaches its facets and its key" begin
    values = Float32[cos(t)^2 for t in range(0, π / 2, length=5), p in range(0, 2π, length=9)]
    solid = PlacedPatternElement(values; theta_range=(0, π / 2))
    clear = PlacedPatternElement(values; theta_range=(0, π / 2), alpha=0.4)
    state, style = SurfaceState(; show_mesh=false), SurfaceStyle()
    @test all(color -> color[4] == 1.0f0, plot3_geometry(solid, state, style).colors)
    @test all(color -> color[4] ≈ 0.4f0, plot3_geometry(clear, state, style).colors)
    @test plot3_content_hash(solid) != plot3_content_hash(clear)
    @test PlacedPatternElement(clear; label="x").alpha ≈ 0.4f0
end

import GLFW
using FileIO
using ColorTypes: red, green, blue

function plot3_gl_available()
    try
        GLFW.DestroyWindow(GLFW.Window(name="Fugl plot3 probe", resolution=(16, 16), visible=false))
        return true
    catch
        return false
    end
end

if plot3_gl_available()
    @testset "On the GPU, a translucent element hides nothing behind it" begin
        # Two flat squares seen from above: an opaque red one low, a translucent blue one high —
        # listed first, so drawn first if translucency were not a pass of its own, writing a depth
        # that would reject the red one behind it.
        square(z, color) = Mesh3Element(Point3f[(0, 0, z), (1, 0, z), (1, 1, z), (0, 1, z)],
            [(1, 2, 3), (1, 3, 4)]; color=color)
        elements = [square(1.0f0, Vec4{Float32}(0, 0, 1, 0.5)), square(0.0f0, Vec4{Float32}(1, 0, 0, 1))]
        state = SurfaceState(; show_mesh=false, elevation=Float32(π / 2 - 0.01), azimuth=0.0f0)
        style = SurfaceStyle(; shading=0.0f0)
        file = joinpath(mktempdir(), "translucent.png")
        Fugl.screenshot(() -> SurfacePlot(elements, style, state), file, 200, 200)
        pixel = load(file)[100, 100]
        @test red(pixel) > 0.3      # the opaque square, seen through
        @test blue(pixel) > 0.3     # the translucent one, over it
        @test green(pixel) < 0.1    # and not the white background, which is what a rejected red leaves

        # The other way up, the opaque square hides the translucent one behind it.
        elements = [square(0.0f0, Vec4{Float32}(0, 0, 1, 0.5)), square(1.0f0, Vec4{Float32}(1, 0, 0, 1))]
        Fugl.screenshot(() -> SurfacePlot(elements, style, state), file, 200, 200)
        pixel = load(file)[100, 100]
        @test red(pixel) > 0.9
        @test blue(pixel) < 0.1
    end

    @testset "On the GPU, two translucent elements that cross blend where they cross" begin
        # A level red square and a blue one tilted through it, both nearly opaque, seen from above:
        # where the blue is above the red it must show blue, and where it dips below, red. Sorted
        # as wholes, one colour won on both sides.
        quad(corners, color) = Mesh3Element(Point3f.(corners), [(1, 2, 3), (1, 3, 4)]; color=color)
        level = quad([(0, 0, 0.5), (1, 0, 0.5), (1, 1, 0.5), (0, 1, 0.5)], Vec4{Float32}(1, 0, 0, 0.95))
        tilted = quad([(0, 0, 0), (1, 0, 1), (1, 1, 1), (0, 1, 0)], Vec4{Float32}(0, 0, 1, 0.95))
        state = SurfaceState(; show_mesh=false, elevation=Float32(π / 2 - 0.01), azimuth=0.0f0)
        style = SurfaceStyle(; shading=0.0f0)
        file = joinpath(mktempdir(), "crossing.png")
        for elements in ([level, tilted], [tilted, level])
            Fugl.screenshot(() -> SurfacePlot(elements, style, state), file, 200, 200)
            image = load(file)
            # Which side of the picture is x = 1 depends on the camera; one side is each colour.
            left, right = image[100, 60], image[100, 140]
            @test (blue(left) > 0.8 && red(right) > 0.8) || (red(left) > 0.8 && blue(right) > 0.8)
        end
    end
end
