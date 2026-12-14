# `test/freetype` looks for `hack_regular.ttf` here; read on the first font search, so set first.
ENV["FREETYPE_ABSTRACTION_FONT_PATH"] = joinpath(@__DIR__, "freetype")

using Test
using Fugl

include("freetype/runtests.jl")
include("svg/runtests.jl")

include("test_view_immutability.jl")
include("test_callback_wrappers.jl")
include("test_tick_label_formatting.jl")
include("test_input_clip.jl")
include("test_dialog.jl")
include("test_content_scale.jl")
include("test_headless.jl")
include("test_svg_backend.jl")
include("test_pdf_backend.jl")
include("test_raster_export.jl")
include("test_svg_image.jl")
include("test_rotate_clip.jl")
include("test_framebuffer_text.jl")
include("test_text_history.jl")
include("test_spelling.jl")
include("test_pattern_plot.jl")
include("doctest.jl")