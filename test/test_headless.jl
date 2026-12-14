using Test
using Fugl

# Rendering the component zoo with NullBackend must not touch OpenGL. No window is created here,
# so there is no GL context: any drawing call that escaped the backend seam fails loudly instead
# of silently working on whatever context happened to be current.
@testset "Headless rendering" begin
    @testset "component zoo renders with no GL context" begin
        @test Fugl.render_headless(Fugl.component_zoo) === nothing
    end

    @testset "component zoo renders without FreeType" begin
        Fugl.clear_font_cache!()
        @test Fugl.render_headless(Fugl.component_zoo; freetype=false) === nothing
        @test isempty(Fugl.font_cache)
    end

    @testset "the GL backend is restored afterwards" begin
        @test Fugl.current_backend() isa GLBackend
        @test Fugl.gl_active()
    end

    @testset "a render leaves the caller's GL state as it found it" begin
        # `GL_STATE` is one global shared by everything drawing on this thread, and each of these
        # entry points reseeds it for its own surface — emptying the framebuffer, viewport and
        # scissor stacks. Started from inside a live frame, as an export from a running app is,
        # that hands the frame back a tracker describing the export instead of the window: the next
        # `pop_viewport!` restores the export's rectangle as a real `glViewport` and the rest of the
        # frame is drawn into a corner of the screen.
        renders = [
            ("render_headless", () -> Fugl.render_headless(Fugl.component_zoo; width=208.0f0, height=80.0f0)),
            ("render_svg", () -> Fugl.render_svg(Fugl.component_zoo; width=208.0f0, height=80.0f0)),
            ("render_pdf", () -> Fugl.render_pdf(Fugl.component_zoo; width=208.0f0, height=80.0f0)),
        ]

        # The tracker alone is under test, and there is no GL context here: the stand-in frame is
        # pushed under NullBackend, so its pushes and pops touch no OpenGL.
        for (name, render) in renders
            Fugl.with_backend(Fugl.NullBackend()) do
                Fugl.initialize_gl_state_headless!(Int32(1600), Int32(1200))
                Fugl.push_viewport!(Int32(0), Int32(0), Int32(1600), Int32(1200))
                Fugl.push_framebuffer!(UInt32(7))

                before = Fugl.snapshot_gl_state()
                render()
                after = Fugl.snapshot_gl_state()

                @test after.current_viewport == before.current_viewport
                @test after.viewport_stack == before.viewport_stack
                @test after.current_framebuffer == before.current_framebuffer
                @test after.framebuffer_stack == before.framebuffer_stack
                @test after.current_scissor == before.current_scissor
                @test after.scissor_stack == before.scissor_stack

                Fugl.pop_framebuffer!()
                Fugl.pop_viewport!()
            end
        end
    end

    @testset "caches reset to a pristine state" begin
        Fugl.reset_all_caches!()
        @test Fugl.GLYPH_ATLAS[] === nothing
        @test isempty(Fugl.font_cache)
        @test isempty(Fugl.texture_cache)
        @test isempty(Fugl._render_caches)
        @test Fugl.CURRENT_DPI_SCALING[] === nothing
    end
end
