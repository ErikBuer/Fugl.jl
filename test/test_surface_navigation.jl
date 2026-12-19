using Test
using Fugl
using Fugl: surface_project_cube, remember_surface_projection!, surface_scroll_rotation,
    pattern_display_range, Point2f, Point3f, Vec4, detect_click

const NAV_W = 400.0f0
const NAV_H = 300.0f0

nav_fit(azimuth, elevation, zoom) = fit_surface_projection(Rectangle(0.0f0, 0.0f0, NAV_W, NAV_H);
    azimuth=azimuth, elevation=elevation, zoom=zoom,
    x_range=(0.0f0, 1.0f0), y_range=(0.0f0, 1.0f0), z_range=(0.0f0, 1.0f0))
nav_projection(state::SurfaceState) = surface_targeted(nav_fit(state.azimuth, state.elevation, state.zoom), state.target)

"""The box point the cursor is over, in the screen plane through the target."""
function nav_point_under(projection::SurfaceProjection, target, cursor_x, cursor_y)
    middle = surface_project_cube(projection, target)
    a = (cursor_x - middle[1]) / projection.scale
    b = -(cursor_y - middle[2]) / projection.scale
    return ntuple(i -> target[i] + a * projection.right[i] + b * projection.up[i], 3)
end

"""One frame of input over a plot at the origin."""
function nav_input(; x=200, y=150, scroll=(0, 0), precise=false, pinch=0,
    shift=false, control=false, alt=false, drag=nothing, drag_start=(200, 150), double=false)
    input = InputState()
    input.x, input.y = Float32(x), Float32(y)
    input.scroll_x, input.scroll_y = Float32.(scroll)
    input.scroll_precise = precise
    input.magnification = Float32(pinch)
    input.modifier_keys = ModifierKeys(shift, control, alt, false, false, false)
    input.was_double_clicked[LeftButton] = double
    if drag !== nothing
        input.is_dragging[drag] = true
        input.drag_start_position[drag] = Float32.(drag_start)
    end
    return input
end

navigate(state, input; pick=(_...) -> nothing) =
    surface_navigation(state, input, 0.0f0, 0.0f0, NAV_W, NAV_H; pick=pick)

@testset "The target is where the box's middle was" begin
    state = SurfaceState()
    fitted = nav_projection(state)
    @test surface_targeted(fitted, (0.0f0, 0.0f0, 0.0f0)) === fitted
    moved = nav_projection(SurfaceState(state; target=(0.2f0, -0.1f0, 0.3f0)))
    @test surface_project_cube(moved, (0.2f0, -0.1f0, 0.3f0)) ≈ surface_project_cube(fitted, (0.0f0, 0.0f0, 0.0f0))
end

@testset "Pan moves the picture by as many points" begin
    state = SurfaceState()
    projection = nav_projection(state)
    panned = surface_pan(state, projection, 30.0f0, -20.0f0)
    point = (0.3f0, 0.1f0, -0.2f0)
    @test surface_project_cube(nav_projection(panned), point) ≈ surface_project_cube(projection, point) + Point2f(30, -20)
end

@testset "Zoom keeps the point under the cursor" begin
    for state in (SurfaceState(), SurfaceState(; target=(0.1f0, 0.2f0, -0.1f0), zoom=2.0f0))
        projection = nav_projection(state)
        cursor = (310.0f0, 70.0f0)
        point = nav_point_under(projection, state.target, cursor...)
        zoomed = surface_zoom_at(state, projection, 0.5f0, cursor...)
        @test zoomed.zoom ≈ 2 * state.zoom
        @test surface_project_cube(nav_projection(zoomed), point) ≈ Point2f(cursor...) atol = 1.0e-3
    end
end

@testset "Fit and standard views" begin
    state = SurfaceState(; zoom=3.0f0, target=(0.3f0, 0.0f0, 0.0f0))
    fitted = fit_surface_view(state)
    @test fitted.zoom == 1.0f0 && fitted.target == (0.0f0, 0.0f0, 0.0f0)
    @test fitted.azimuth == state.azimuth
    right, up, view = surface_view_axes(surface_standard_view(state, :front).azimuth, 0.0f0)
    @test collect(right) ≈ [1, 0, 0] atol = 1.0e-6
    @test collect(view) ≈ [0, -1, 0] atol = 1.0e-6
    top = surface_standard_view(state, :top)
    @test top.elevation == SURFACE_MAX_ELEVATION && top.zoom == 1.0f0
    @test_throws ArgumentError surface_standard_view(state, :sideways)
end

@testset "The gestures" begin
    state = SurfaceState()
    remember_surface_projection!(state.cache_id, nav_projection(state), 0.0f0, 0.0f0, nav_fit)

    # Trackpad: two fingers pan, Shift + two fingers orbit, a pinch zooms.
    panned = navigate(state, nav_input(; scroll=(1, 0), precise=true))
    @test panned.target != state.target && panned.azimuth == state.azimuth && panned.zoom == state.zoom
    orbited = navigate(state, nav_input(; scroll=(1, 0), precise=true, shift=true))
    @test orbited.azimuth < state.azimuth && orbited.target == state.target
    @test navigate(state, nav_input(; pinch=0.2)).zoom > state.zoom

    # Mouse: the wheel zooms in and out, plain or with Ctrl/Cmd.
    @test navigate(state, nav_input(; scroll=(0, 1))).zoom > state.zoom
    @test navigate(state, nav_input(; scroll=(0, -1))).zoom < state.zoom
    @test navigate(state, nav_input(; scroll=(0, 1), control=true)).zoom > state.zoom
    @test navigate(state, nav_input(; scroll=(0, 1), alt=true)) === nothing
    # Not over the plot: nothing.
    @test navigate(state, nav_input(; x=500, scroll=(0, 1))) === nothing

    # Middle drag pans, anchored where the drag is first seen (so the press's threshold does not
    # jump the picture); Shift + middle drag and left drag orbit.
    pan = navigate(state, nav_input(; x=230, drag=MiddleButton))
    @test pan.drag_anchor.mode === :pan && pan.target == state.target
    middle(s) = surface_project_cube(nav_projection(s), (0.0f0, 0.0f0, 0.0f0))
    pan = navigate(pan, nav_input(; x=260, drag=MiddleButton))
    @test middle(pan) ≈ middle(state) + Point2f(30, 0)
    pan = navigate(pan, nav_input(; x=290, y=140, drag=MiddleButton))
    @test middle(pan) ≈ middle(state) + Point2f(60, -10)
    @test navigate(state, nav_input(; x=230, drag=MiddleButton, shift=true)).drag_anchor.mode === :orbit
    left = navigate(state, nav_input(; x=230, drag=LeftButton))
    @test left.drag_anchor.mode === :orbit
    @test navigate(left, nav_input(; x=260, drag=LeftButton)).azimuth < state.azimuth
    # A drag that began outside the plot is someone else's.
    @test navigate(state, nav_input(; x=230, drag=LeftButton, drag_start=(500, 10))) === nothing

    # Released, the anchor goes; while dragging it stays.
    @test surface_navigation_released(pan, nav_input()).drag_anchor === nothing
    @test surface_navigation_released(pan, nav_input(; drag=MiddleButton)) === nothing

    # A double-click fits.
    @test navigate(panned, nav_input(; double=true)).target == (0.0f0, 0.0f0, 0.0f0)
    @test navigate(state, nav_input(; double=true)) === nothing
end

@testset "An orbit turns about the point under the press" begin
    state = SurfaceState(; zoom=1.5f0, target=(0.1f0, 0.0f0, 0.05f0))
    remember_surface_projection!(state.cache_id, nav_projection(state), 0.0f0, 0.0f0, nav_fit)
    pivot = (0.3f0, -0.2f0, 0.1f0)
    press = Tuple(surface_project_cube(nav_projection(state), pivot))
    picked = Ref{Any}(nothing)
    pick(cache_id, remembered, local_x, local_y) = (picked[] = (local_x, local_y); pivot)

    first = navigate(state, nav_input(; x=press[1] + 5, y=press[2], drag=LeftButton, drag_start=press); pick=pick)
    @test picked[] == (press[1], press[2])          # asked at the press, not where the drag is seen
    @test first.drag_anchor.pivot == pivot
    turned = navigate(first, nav_input(; x=press[1] + 90, y=press[2] + 40, drag=LeftButton, drag_start=press); pick=pick)
    @test turned.azimuth != state.azimuth && turned.elevation != state.elevation
    @test collect(surface_project_cube(nav_projection(turned), pivot)) ≈ collect(press) atol = 1.0e-3

    # Over nothing, it turns about the target, which stays put.
    plain = navigate(state, nav_input(; x=205, drag=LeftButton))
    plain = navigate(plain, nav_input(; x=290, drag=LeftButton))
    @test plain.target == state.target && plain.azimuth != state.azimuth
end

@testset "A pattern plot: the scale before the camera" begin
    values = Float32[cos(t)^2 for t in range(0, π, length=19), p in range(0, 2π, length=37)]
    elements = [PatternElement(values)]
    state = PatternState(; r_min=0, r_max=1, auto_scale=false)
    latest = Ref(state)
    frame(input) = begin
        result = detect_click(PatternPlot(elements, PatternStyle(), latest[], s -> latest[] = s),
            input, 0.0f0, 0.0f0, NAV_W, NAV_H, Int32(0))
        result === nothing || result.action()
        latest[]
    end
    after = frame(nav_input(; scroll=(0, 1), control=true))
    @test after.r_max != state.r_max && after.camera.zoom == state.camera.zoom
    latest[] = state
    after = frame(nav_input(; scroll=(0, 1), alt=true))
    @test after.r_min != state.r_min && after.r_max == state.r_max
    latest[] = state
    after = frame(nav_input(; pinch=0.2))
    @test after.camera.zoom > state.camera.zoom && after.r_max == state.r_max
    latest[] = state
    after = frame(nav_input(; scroll=(0, 1)))
    @test after.camera.zoom > state.camera.zoom
end

import GLFW

function navigation_gl_available()
    try
        GLFW.DestroyWindow(GLFW.Window(name="Fugl navigation probe", resolution=(16, 16), visible=false))
        return true
    catch
        return false
    end
end

if navigation_gl_available()
    @testset "On the GPU, the point under the cursor is read back from the depth" begin
        # Seen from straight above: a red square at the top of the z range, a small one at the
        # bottom only to give the range its floor. The middle of the picture is the top square's
        # middle, at box z = z_aspect / 2.
        square(low, high, z) = Mesh3Element(Point3f[(low, low, z), (high, low, z), (high, high, z), (low, high, z)],
            [(1, 2, 3), (1, 3, 4)]; color=Vec4{Float32}(1, 0, 0, 1))
        state = SurfaceState(; show_mesh=false, azimuth=-Float32(π) / 2, elevation=SURFACE_MAX_ELEVATION)
        picks = Ref{Any}(nothing)
        probe = CustomDraw() do _
            remembered = Fugl.SURFACE_LAST_PROJECTIONS[state.cache_id]
            middle = surface_project_cube(remembered.projection, (0.0f0, 0.0f0, 0.0f0))
            local_x, local_y = middle[1] - remembered.origin_x, middle[2] - remembered.origin_y
            picks[] = (Fugl.surface_pick_point(state.cache_id, remembered, local_x, local_y),
                Fugl.surface_pick_point(state.cache_id, remembered, 1.0f0, 1.0f0))
            nothing
        end
        plot = SurfacePlot([square(0.0f0, 1.0f0, 1.0f0), square(0.0f0, 0.01f0, 0.0f0)], SurfaceStyle(), state)
        Fugl.screenshot(() -> Column(AbstractView[plot, probe]), joinpath(mktempdir(), "pick.png"), 300, 600)
        under_middle, under_corner = picks[]
        @test under_middle !== nothing
        @test collect(under_middle) ≈ [0, 0, state.z_aspect / 2] atol = 0.02
        @test under_corner === nothing       # the background: nothing drawn, nothing to turn about
    end
end
