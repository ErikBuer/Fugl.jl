using Test
using Fugl
using Fugl: GLFW
import Fugl: GL
import ModernGL

# `render_png` is the one export path that needs a GPU, and the one that runs *inside* a live
# frame — so what is worth testing is not only that it produces an image, but that it hands the
# context back exactly as it found it. A leaked framebuffer binding, viewport or clear colour shows
# up as a flash in the running app and as nothing at all in a headless test.

"""
An offscreen GL context, or `nothing` where one cannot be created.

Skipping is the right outcome on a machine with no GPU or display: the raster path genuinely
cannot work there, and a failure would say nothing new.
"""
function offscreen_context()
    try
        window = GLFW.Window(name="Fugl raster test", resolution=(320, 240), visible=false)
        GL.begin_context!()
        GLFW.MakeContextCurrent(window)
        Fugl.enable_alpha_blending!()
        Fugl.initialize_shaders()
        Fugl.initialize_plot_shaders()
        Fugl.initialize_gl_state!()
        Fugl.get_default_font()
        return window
    catch
        return nothing
    end
end

@testset "Raster export" begin
    window = offscreen_context()

    if window === nothing
        @info "no OpenGL context available; skipping the raster export tests"
        @test true
    else
        try
            @testset "renders a PNG" begin
                bytes = Fugl.render_png(() -> Fugl.Container(Fugl.TextLabel("raster")); width=160, height=120)
                @test bytes !== nothing
                @test bytes[1:8] == UInt8[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
            end

            @testset "the context is handed back as it was found" begin
                # Set distinctive state, render, and check every piece of it survived. This is what
                # keeps the export usable from inside a running frame.
                ModernGL.glClearColor(0.25f0, 0.5f0, 0.75f0, 1.0f0)
                # Through the tracker, as a live frame sets it: `render_png` restores what it tracks.
                Fugl.push_viewport!(Int32(0), Int32(0), Int32(320), Int32(240))

                before = Vector{Float32}(undef, 4)
                ModernGL.glGetFloatv(ModernGL.GL_COLOR_CLEAR_VALUE, before)

                Fugl.render_png(() -> Fugl.Container(Fugl.TextLabel("x")); width=100, height=80)

                after = Vector{Float32}(undef, 4)
                ModernGL.glGetFloatv(ModernGL.GL_COLOR_CLEAR_VALUE, after)
                @test after == before

                # Drawing into the default framebuffer again, at full size — not into the export's
                # buffer at its size, which is what a leak here would leave behind.
                binding = Ref{Int32}(0)
                ModernGL.glGetIntegerv(ModernGL.GL_FRAMEBUFFER_BINDING, binding)
                @test binding[] == 0

                viewport = Vector{Int32}(undef, 4)
                ModernGL.glGetIntegerv(ModernGL.GL_VIEWPORT, viewport)
                @test viewport == Int32[0, 0, 320, 240]
                Fugl.pop_viewport!()
            end

            @testset "a degenerate size renders nothing" begin
                @test Fugl.render_png(() -> Fugl.EmptyView(); width=0, height=10) === nothing
                @test Fugl.render_png(() -> Fugl.EmptyView(); width=10, height=0) === nothing
            end
        finally
            GLFW.DestroyWindow(window)
            Fugl.reset_all_caches!()
        end
    end
end
