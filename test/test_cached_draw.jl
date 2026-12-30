using Test
using Fugl
using Fugl: Vec4f, GLFW
using ColorTypes: red, green, blue

# Where `cached_draw` asked for the content to be drawn, and whether into a depth-buffered cache.
const CachedDrawCall = @NamedTuple{x::Float32, y::Float32, width::Float32, height::Float32, depth::Bool}

"""
A view that draws through `cached_draw` once per entry of `hashes`, each with that content hash:
the left half of its rectangle red, over a blue background. `calls` records every time the content
was actually drawn.
"""
struct CachedProbe <: AbstractView
    cache_id::UInt64
    hashes::Vector{UInt}
    with_depth::Bool
    cached::Bool
    calls::Vector{CachedDrawCall}
end

CachedProbe(hashes; with_depth=false, cached=true) =
    CachedProbe(Fugl.generate_cache_id(), UInt.(hashes), with_depth, cached, CachedDrawCall[])

const PROBE_BACKGROUND = Vec4f(0, 0, 1, 1)

function Fugl.interpret_view(view::CachedProbe, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Fugl.Mat4{Float32}, cursor_position::Fugl.Point2f, window_size::Fugl.Size)
    for content_hash in view.hashes
        Fugl.cached_draw(view.cache_id, content_hash, x, y, width, height, projection_matrix;
            background=PROBE_BACKGROUND, with_depth=view.with_depth, cached=view.cached) do x, y, width, height, projection
            push!(view.calls, (x=x, y=y, width=width, height=height, depth=Fugl.drawing_into_depth_cache(view.cache_id)))
            Fugl.draw_rectangle(Fugl.current_backend(), Fugl.generate_rectangle_vertices(x, y, width / 2, height),
                Vec4f(1, 0, 0, 1), projection)
        end
    end
end

function cached_draw_gl_available()
    try
        GLFW.DestroyWindow(GLFW.Window(name="Fugl cached draw probe", resolution=(16, 16), visible=false))
        return true
    catch
        return false
    end
end

cached_draw_rgb(pixel) = (Float32(red(pixel)), Float32(green(pixel)), Float32(blue(pixel)))

@testset "Cached draw" begin
    @testset "a vector export draws the content at its place, over its background" begin
        probe = CachedProbe([1]; with_depth=true)
        svg = Fugl.render_svg(() -> Padding(probe, 10.0f0); width=200.0f0, height=100.0f0)
        @test probe.calls == [(x=10.0f0, y=10.0f0, width=180.0f0, height=80.0f0, depth=false)]
        background = findfirst("rgb(0,0,255)", svg)
        content = findfirst("rgb(255,0,0)", svg)
        @test background !== nothing && content !== nothing
        @test first(background) < first(content)
    end

    @testset "`cached=false` draws the content at its place" begin
        probe = CachedProbe([1]; cached=false)
        Fugl.render_headless(() -> Padding(probe, 10.0f0); width=200.0f0, height=100.0f0, freetype=false)
        @test probe.calls == [(x=10.0f0, y=10.0f0, width=180.0f0, height=80.0f0, depth=false)]
    end

    @testset "without OpenGL the content is still drawn, once" begin
        probe = CachedProbe([1]; with_depth=true)
        Fugl.render_headless(() -> probe; width=200.0f0, height=100.0f0, freetype=false)
        @test length(probe.calls) == 1
        @test !only(probe.calls).depth
    end

    @testset "an area of no pixels draws nothing" begin
        probe = CachedProbe([1])
        Fugl.render_headless(() -> FixedHeight(probe, 0.0f0); width=200.0f0, height=100.0f0, freetype=false)
        @test isempty(probe.calls)
    end

    if !cached_draw_gl_available()
        @info "no OpenGL context available; skipping the GPU cached draw tests"
    else
        @testset "on the GPU the content is drawn when its hash changes, and blitted otherwise" begin
            # Three draws in one frame: the second finds the first's picture, the third a new hash.
            probe = CachedProbe([1, 1, 2])
            file = joinpath(mktempdir(), "cached.png")
            screenshot(() -> Padding(probe, 10.0f0), file, 200, 100)
            # Into the framebuffer, whose origin is the view's corner.
            @test probe.calls == fill((x=0.0f0, y=0.0f0, width=180.0f0, height=80.0f0, depth=false), 2)

            image = Fugl.decode_image_file(file)   # rows top to bottom, columns left to right
            @test cached_draw_rgb(image[50, 50]) == (1.0f0, 0.0f0, 0.0f0)     # the content
            @test cached_draw_rgb(image[50, 150]) == (0.0f0, 0.0f0, 1.0f0)    # the background
            @test cached_draw_rgb(image[5, 5]) != (0.0f0, 0.0f0, 1.0f0)       # outside the view
        end

        @testset "on the GPU a view that only moves is blitted, not drawn again" begin
            # One view at two places in a frame: the second finds the first's picture.
            probe = CachedProbe([1])
            file = joinpath(mktempdir(), "moved.png")
            screenshot(() -> Row(AbstractView[probe, probe]; spacing=0.0f0), file, 200, 100)
            @test probe.calls == [(x=0.0f0, y=0.0f0, width=100.0f0, height=100.0f0, depth=false)]

            image = Fugl.decode_image_file(file)
            @test cached_draw_rgb(image[50, 25]) == (1.0f0, 0.0f0, 0.0f0)
            @test cached_draw_rgb(image[50, 75]) == (0.0f0, 0.0f0, 1.0f0)
            @test cached_draw_rgb(image[50, 125]) == (1.0f0, 0.0f0, 0.0f0)
            @test cached_draw_rgb(image[50, 175]) == (0.0f0, 0.0f0, 1.0f0)
        end

        @testset "on the GPU `with_depth` gives the content a depth buffer" begin
            probe = CachedProbe([1]; with_depth=true)
            screenshot(() -> probe, joinpath(mktempdir(), "depth.png"), 200, 100)
            @test probe.calls == [(x=0.0f0, y=0.0f0, width=200.0f0, height=100.0f0, depth=true)]
        end
    end
end
