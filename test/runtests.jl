# `test/freetype` looks for `hack_regular.ttf` here; read on the first font search, so set first.
ENV["FREETYPE_ABSTRACTION_FONT_PATH"] = joinpath(@__DIR__, "freetype")

using Test
using Fugl

# CI (GitHub sets `CI=true`) runs only the structural rules every view must keep and the doctests;
# the rest are development tests, run locally with `Pkg.test()`. `FUGL_FULL_TESTS=true` runs them
# in CI too.
const FULL_TESTS = get(ENV, "CI", "false") != "true" || get(ENV, "FUGL_FULL_TESTS", "false") == "true"

include("test_view_immutability.jl")
include("test_callback_wrappers.jl")

if FULL_TESTS
    include("freetype/runtests.jl")
    include("svg/runtests.jl")
    include("xml/runtests.jl")

    include("test_app_log.jl")
    include("test_geometry.jl")
    include("test_tick_label_formatting.jl")
    include("test_plot_data.jl")
    include("test_plot_mesh.jl")
    include("test_plot_vectors.jl")
    include("test_input_clip.jl")
    include("test_animation.jl")
    include("test_dialog.jl")
    include("test_content_scale.jl")
    include("test_any_view.jl")
    include("test_headless.jl")
    include("test_svg_backend.jl")
    include("test_pdf_backend.jl")
    include("test_raster_export.jl")
    include("test_png_decode.jl")
    include("test_custom_draw.jl")
    include("test_cached_draw.jl")
    include("test_svg_image.jl")
    include("test_rotate_clip.jl")
    include("test_framebuffer_text.jl")
    include("test_text_history.jl")
    include("test_spelling.jl")
    include("test_math.jl")
    include("test_pattern_plot.jl")
    include("test_plot3_scene.jl")
    include("test_surface_navigation.jl")
end

include("doctest.jl")
