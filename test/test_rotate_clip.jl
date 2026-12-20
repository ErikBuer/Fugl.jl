using Test
using Fugl
using Fugl: GLFW
import Fugl: GL
import ModernGL

"""
An offscreen GL context, or `nothing` where one cannot be created — see `test_raster_export.jl`,
whose helper this mirrors. What is tested is pixels, so there is nothing to test without one.
"""
function rotate_clip_context()
    try
        window = GLFW.Window(name="Fugl rotate clip test", resolution=(320, 240), visible=false)
        GL.begin_context!()
        GLFW.MakeContextCurrent(window)
        Fugl.enable_alpha_blending!()
        Fugl.initialize_shaders()
        Fugl.initialize_plot_shaders()
        Fugl.initialize_gl_state!()
        Fugl.get_default_font()
        # The glyph atlas is a global whose texture belongs to the context it was made in; a test
        # file run after another has destroyed its context would sample a dead texture's id.
        Fugl.clear_glyph_atlas!()
        return window
    catch
        return nothing
    end
end

"""
A view that renders its child inside a scissor clip — which is how the bug is reached in practice.

Nothing in Fugl itself clips around arbitrary children (only `Plot` does, around its own traces), so
the caller this reproduces is on the application side: a schematic canvas draws each element's ports
inside `with_scissor_clip`, and a rotated label among them is what went missing. A few lines here
model that exactly.
"""
struct ScissorClipView <: Fugl.AbstractView
    child::Fugl.AbstractView
end

Fugl.measure(view::ScissorClipView) = Fugl.measure(view.child)
Fugl.apply_layout(::ScissorClipView, x::Float32, y::Float32, w::Float32, h::Float32) = (x, y, w, h)

function Fugl.interpret_view(view::ScissorClipView, x::Float32, y::Float32, w::Float32, h::Float32,
    projection_matrix::Fugl.Mat4{Float32}, cursor_position::Fugl.Point2f, window_size::Fugl.Size)
    # The child is placed in the *right half* of the area and clipped to it, deliberately: a clip
    # rect that happens to start at the surface's origin hides any confusion between the window's
    # pixel space and some other surface's, and that is the case worth reproducing.
    child_x = x + w / 2
    child_w = w / 2

    scale = Fugl.render_scale()
    left = Int32(round(child_x * scale))
    # The scissor origin is the bottom of the surface, so a top-down y is flipped through it.
    bottom = Int32(round((window_size.height - (y + h)) * scale))
    width = Int32(round(child_w * scale))
    height = Int32(round(h * scale))

    Fugl.with_scissor_clip(left, bottom, width, height) do
        Fugl.interpret_view(view.child, child_x, y, child_w, h, projection_matrix, cursor_position,
            window_size)
    end
end

"""
`ScissorClipView`'s layout without the clip — the control the clipped render is compared against.
"""
struct NoClipView <: Fugl.AbstractView
    child::Fugl.AbstractView
end

Fugl.measure(view::NoClipView) = Fugl.measure(view.child)
Fugl.apply_layout(::NoClipView, x::Float32, y::Float32, w::Float32, h::Float32) = (x, y, w, h)

Fugl.interpret_view(view::NoClipView, x::Float32, y::Float32, w::Float32, h::Float32,
    projection_matrix::Fugl.Mat4{Float32}, cursor_position::Fugl.Point2f, window_size::Fugl.Size) =
    Fugl.interpret_view(view.child, x + w / 2, y, w / 2, h, projection_matrix, cursor_position,
        window_size)

"""
How many bytes of `png` differ from the first pixel's worth — a cheap "is anything drawn" that needs
no image decoding. Two renders of the same view give the same number; a blank one gives far fewer.
"""
ink(png::Vector{UInt8})::Int = count(!=(png[end-8]), png)

@testset "Rotate inside a scissor clip" begin
    window = rotate_clip_context()

    if window === nothing
        @info "no OpenGL context available; skipping the rotate/clip tests"
        @test true
    else
        try
            rotated(_) = Fugl.Container(Fugl.Rotate(Fugl.Text("SIDEWAYS"); rotation_degrees=90.0f0))

            @testset "a rotated child draws the same inside a clip as outside one" begin
                # The comparison is the test: the same view, rendered once normally and once with a
                # scissor clip active around it. When `Rotate` rendered through a framebuffer of
                # its own, the second came out blank.
                # The same child, in the same place, without the clip — so the two images differ in
                # nothing but whether a scissor was active.
                plain = Fugl.render_png(width=160, height=120) do
                    NoClipView(rotated(:plain))
                end
                @test plain !== nothing

                clipped = Fugl.render_png(width=160, height=120) do
                    ScissorClipView(rotated(:clipped))
                end
                @test clipped !== nothing

                # Both have ink, and comparably much of it.
                @test ink(plain) > 0
                @test ink(clipped) > 0
                @test ink(clipped) > ink(plain) ÷ 2
            end

            @testset "a quarter turn is the upright text, turned texel for texel" begin
                # A quarter turn maps the pixel grid onto itself, so nothing about the label should
                # be resampled: the same coverage values, in a different arrangement. A rotation
                # drawn by resampling an offscreen copy — or merely placed half a pixel off the
                # grid — smears every stroke and fails this.
                coverage(degrees) = begin
                    png = Fugl.render_png(width=120, height=120) do
                        Fugl.Rotate(Fugl.Text("Rotated Ag"); rotation_degrees=degrees)
                    end
                    image = Fugl.FileIO.load(Fugl.FileIO.Stream{Fugl.FileIO.format"PNG"}(IOBuffer(png)))
                    sort(vec(Fugl.ColorTypes.alpha.(image)))
                end
                upright = coverage(0.0f0)
                @test sum(upright) > 0
                @test coverage(90.0f0) == upright
                @test coverage(-90.0f0) == upright
                @test coverage(180.0f0) == upright
            end

            @testset "an outer clip is restored afterwards" begin
                # Whatever was clipping before the rotated child has to be clipping after it, or
                # everything drawn later leaks outside its region.
                Fugl.push_scissor!(Int32(10), Int32(10), Int32(100), Int32(80))
                try
                    before = Fugl.GL_STATE.current_scissor
                    Fugl.render_png(() -> rotated(:restore); width=160, height=120)
                    @test Fugl.GL_STATE.current_scissor == before
                finally
                    Fugl.pop_scissor!()
                end
            end
        finally
            GLFW.DestroyWindow(window)
        end
    end
end
