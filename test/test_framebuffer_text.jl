using Test
using Fugl
using Fugl: GLFW
import Fugl: GL
import ModernGL
import Fugl: FileIO, ColorTypes

function framebuffer_text_context()
    try
        window = GLFW.Window(name="Fugl framebuffer text test", resolution=(320, 240), visible=false)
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
Its child, rendered into a framebuffer cleared to transparent and composited back — the shape of
every cached view, without any one view's own drawing.
"""
struct CachedThroughFramebuffer <: Fugl.AbstractView
    child::Fugl.AbstractView
end

Fugl.measure(view::CachedThroughFramebuffer) = Fugl.measure(view.child)
Fugl.apply_layout(::CachedThroughFramebuffer, x::Float32, y::Float32, w::Float32, h::Float32) = (x, y, w, h)

function Fugl.interpret_view(view::CachedThroughFramebuffer, x::Float32, y::Float32, w::Float32, h::Float32,
    projection_matrix::Fugl.Mat4{Float32}, cursor_position::Fugl.Point2f, window_size::Fugl.Size)
    scale = Fugl.render_scale()
    width_px = Int32(round(w * scale))
    height_px = Int32(round(h * scale))
    framebuffer, texture, _ = Fugl.create_render_framebuffer(width_px, height_px)
    try
        Fugl.push_framebuffer!(framebuffer)
        Fugl.push_viewport!(Int32(0), Int32(0), width_px, height_px)
        try
            Fugl.clear_color_buffer(0.0f0, 0.0f0, 0.0f0, 0.0f0)
            local_projection = Fugl.get_orthographic_matrix(0.0f0, w, h, 0.0f0, -1.0f0, 1.0f0)
            Fugl.interpret_view(view.child, 0.0f0, 0.0f0, w, h, local_projection, cursor_position, window_size)
        finally
            Fugl.pop_viewport!()
            Fugl.pop_framebuffer!()
        end
        Fugl.draw_cached_texture(Fugl.current_backend(), texture, x, y, w, h, projection_matrix)
    finally
        ModernGL.glDeleteFramebuffers(1, Ref(framebuffer))
        ModernGL.glDeleteTextures(1, Ref(texture))
    end
end

decode_png(png::Vector{UInt8}) = FileIO.load(FileIO.Stream{FileIO.format"PNG"}(IOBuffer(png)))

"""
The largest difference between two images in any channel, in 8-bit steps.
"""
function largest_difference(a, b)::Int
    channels(pixel) = (ColorTypes.red(pixel), ColorTypes.green(pixel), ColorTypes.blue(pixel), ColorTypes.alpha(pixel))
    return maximum(zip(a, b)) do (p, q)
        maximum(abs.(Int.(reinterpret.(UInt8, channels(p))) .- Int.(reinterpret.(UInt8, channels(q)))))
    end
end

@testset "Text through a framebuffer" begin
    window = framebuffer_text_context()

    if window === nothing
        @info "no OpenGL context available; skipping the framebuffer text tests"
        @test true
    else
        try
            style = Fugl.TextStyle(size_points=14, color=Fugl.Vec4f(0.9, 0.85, 0.6, 1.0))
            label() = Fugl.Text("Costas.bs — θϕ", style=style, horizontal_align=:left)
            background = Fugl.ContainerStyle(background_color=Fugl.Vec4f(0.1, 0.12, 0.15, 1.0))

            for (name, framed) in (("over transparency", identity),
                                   ("over an opaque panel", child -> Fugl.Container(child; style=background)))
                @testset "$name" begin
                    direct = decode_png(Fugl.render_png(width=200, height=40) do
                        framed(label())
                    end)
                    cached = decode_png(Fugl.render_png(width=200, height=40) do
                        framed(CachedThroughFramebuffer(label()))
                    end)
                    # Equal up to the rounding of one extra 8-bit store and the un-premultiply.
                    @test largest_difference(direct, cached) <= 2
                end
            end
        finally
            GLFW.DestroyWindow(window)
        end
    end
end
