using Test
using Fugl
using Fugl: Vec4f
using Fugl: GLFW
import ModernGL
using ModernGL: GL_SCISSOR_TEST, GL_COLOR_BUFFER_BIT, GL_ONE, GL_ZERO, GL_DEPTH_TEST
using ColorTypes: red, green, blue

"""
Whether an OpenGL window can be made here; the GPU tests skip where it cannot.
"""
function gl_available()
    try
        window = GLFW.Window(name="Fugl custom draw probe", resolution=(16, 16), visible=false)
        GLFW.DestroyWindow(window)
        return true
    catch
        return false
    end
end

flat(color) = ContainerStyle(background_color=color, border_width=0.0f0, padding=0.0f0, corner_radius=0.0f0)

rgb(pixel) = (Float32(red(pixel)), Float32(green(pixel)), Float32(blue(pixel)))

@testset "Custom draw" begin
    @testset "vector export draws nothing for it, and does not call it" begin
        calls = Ref(0)
        svg = Fugl.render_svg(() -> CustomDraw(_ -> (calls[] += 1; nothing)); width=40.0f0, height=30.0f0)
        @test calls[] == 0
        @test occursin("<svg", svg)
    end

    if !gl_available()
        @info "no OpenGL context available; skipping the GPU custom draw tests"
        @test true
    else
        width, height = 200, 100
        area_seen = Ref{Union{Nothing,CustomDrawArea}}(nothing)

        function paint_and_break_state(area::CustomDrawArea)
            area_seen[] = area
            x, y, w, h = area.pixels
            ModernGL.glEnable(GL_SCISSOR_TEST)
            ModernGL.glScissor(x, y, w, h)
            ModernGL.glClearColor(1.0f0, 0.0f0, 0.0f0, 1.0f0)
            ModernGL.glClear(GL_COLOR_BUFFER_BIT)
            # Leave GL in a state Fugl cannot draw in.
            ModernGL.glScissor(0, 0, 1, 1)
            ModernGL.glViewport(0, 0, 1, 1)
            ModernGL.glBlendFunc(GL_ONE, GL_ZERO)
            ModernGL.glEnable(GL_DEPTH_TEST)
            ModernGL.glDepthMask(ModernGL.GL_FALSE)
            return nothing
        end

        # What the next custom draw finds: depth writes left off would keep every later clear from
        # clearing the depth buffer (a 3D plot then tested each frame against the last one's depth).
        depth_writes_after = Ref{Union{Nothing,Bool}}(nothing)
        function read_depth_writes(::CustomDrawArea)
            mask = Ref{ModernGL.GLboolean}(0)
            ModernGL.glGetBooleanv(ModernGL.GL_DEPTH_WRITEMASK, mask)
            depth_writes_after[] = mask[] != 0
            return nothing
        end

        # Blue under everything; the custom draw on the left; half-transparent green on the right,
        # drawn after the custom draw broke the blend rule and the viewport.
        ui() = Container(
            Row(AbstractView[
                CustomDraw(paint_and_break_state),
                Container(CustomDraw(read_depth_writes); style=flat(Vec4f(0.0, 1.0, 0.0, 0.5))),
            ]);
            style=flat(Vec4f(0.0, 0.0, 1.0, 1.0)))

        file = joinpath(mktempdir(), "custom_draw.png")
        screenshot(ui, file, width, height)
        image = Fugl.decode_image_file(file)   # rows top to bottom, columns left to right

        @testset "the callback is told its rectangle" begin
            area = area_seen[]
            @test area !== nothing
            # The left of the row (less its spacing), full height. A screenshot has one pixel a
            # point, and pixels count from the bottom.
            @test area.x == 0.0f0 && area.y == 0.0f0
            @test 80.0f0 < area.width <= 100.0f0 && area.height == 100.0f0
            @test area.pixels == (Int32(0), Int32(height - round(Int, area.y + area.height)),
                Int32(round(Int, area.width)), Int32(round(Int, area.height)))
        end

        @testset "it draws over what came before it" begin
            # Blue would mean the background was drawn after the callback: the batch not flushed.
            r, g, b = rgb(image[50, 50])
            @test r > 0.95 && g < 0.05 && b < 0.05
        end

        @testset "depth writes are back on after it" begin
            @test depth_writes_after[] === true
        end

        @testset "what comes after draws with Fugl's state again" begin
            # Half green over blue, blended as Fugl blends. With the callback's blend rule it would
            # be pure green; with its viewport it would not be there at all.
            r, g, b = rgb(image[50, 150])
            @test r < 0.05
            @test isapprox(g, 0.5; atol=0.05)
            @test isapprox(b, 0.5; atol=0.05)
            # And at a corner, outside the 1×1 scissor the callback left behind.
            r, g, b = rgb(image[95, 195])
            @test isapprox(g, 0.5; atol=0.05) && isapprox(b, 0.5; atol=0.05)
        end
    end
end
