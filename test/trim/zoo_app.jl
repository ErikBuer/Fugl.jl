# The component zoo as a trimmed program: what CI builds with `juliac --trim=safe` and runs, and what
# `compare_zoo.jl` holds its output against — the same file run by Julia. See TODO.md.
#
#   julia --project=test/trim -m JuliaC --output-exe zoo_app --project test/trim --trim=safe \
#       --experimental test/trim/zoo_app.jl
#   ./zoo_app out/trimmed                          # the trimmed program
#   julia --project=test/trim test/trim/zoo_app.jl out/julia   # the same under Julia
#   julia --project=test/trim test/trim/compare_zoo.jl out/trimmed out/julia
#
# It renders `component_zoo()` headless and through `screenshot` as PNG, SVG and PDF, so the GL, SVG
# and PDF backends are compiled and verified too. The components that read files — `Image` of a PNG
# and of an SVG, `FileExplorer`, a globe and a flat map — are in a second view, over files it writes
# itself, so the zoo Fugl precompiles never touches the disk. That view also has a `TextField` whose
# callbacks capture a local, as an application's do: the path through `TextField` to `wrap_callback`
# that is compiled for `Function` if a constructor's callback argument is left untyped.
using Fugl
using Fugl: RGBA, N0f8, rgba_n0f8, encode_png, GlobeTileSet

const SVG_DRAWING = """
<svg xmlns="http://www.w3.org/2000/svg" width="64" height="48" viewBox="0 0 64 48">
  <rect x="2" y="2" width="60" height="44" rx="6" fill="#e8eef6" stroke="#36c" stroke-width="2"/>
  <circle cx="22" cy="24" r="10" fill="#c33"/>
  <path d="M 36 34 L 48 12 L 58 34 Z" fill="none" stroke="#393" stroke-width="3" stroke-dasharray="4 2"/>
</svg>
"""

"""
A `height` × `width` picture of a colour gradient.
"""
gradient(height::Int, width::Int, hue::Float32)::Matrix{RGBA{N0f8}} =
    RGBA{N0f8}[rgba_n0f8(column / width, row / height, hue, 1.0f0) for row in 1:height, column in 1:width]

"""
The files the second view reads, written into `directory`: a PNG, an SVG, and a one-level globe tile
set. The tiles are PNG under the `.jpg` names a tile set has — Fugl reads a picture by its bytes.
"""
function write_assets(directory::String)::String
    mkpath(joinpath(directory, "tiles", "L0"))
    write(joinpath(directory, "picture.png"), encode_png(gradient(24, 32, 0.5f0)))
    write(joinpath(directory, "drawing.svg"), SVG_DRAWING)
    for column in 0:1
        write(joinpath(directory, "tiles", "L0", "0_$column.jpg"), encode_png(gradient(16, 16, Float32(column))))
    end
    return directory
end

function files_zoo(directory::String)::AbstractView
    tiles = GlobeTileSet(joinpath(directory, "tiles"), 16, 1)
    edited = Ref("")
    field = TextField(EditorState("A text field");
        on_state_change=state -> (edited[] = state.text; nothing),
        on_change=text -> (edited[] = text; nothing),
        on_focus=() -> (edited[] = directory; nothing),
        on_blur=() -> (edited[] = ""; nothing))
    return Container(Row(AnyView[
        IntrinsicColumn(AnyView[
            FixedWidth(field, 200.0f0),
            FixedHeight(Image(joinpath(directory, "picture.png")), 60.0f0),
            FixedHeight(Image(joinpath(directory, "drawing.svg")), 60.0f0),
            FileExplorer(FileExplorerState(directory)),
        ]),
        Plot3(AbstractPlotElement[GlobeElement(tiles)]),
        Plot(AbstractPlotElement[MapTilesElement(tiles)]),
    ]))
end

function (@main)(args::Vector{String})::Cint
    output = isempty(args) ? "zoo_out" : args[1]
    assets = write_assets(joinpath(output, "assets"))
    render_headless(Fugl.component_zoo)
    render_headless(() -> files_zoo(assets))
    for extension in ("png", "svg", "pdf")
        screenshot(Fugl.component_zoo, joinpath(output, "zoo.$extension"), 1200, 1600)
        screenshot(() -> files_zoo(assets), joinpath(output, "files.$extension"), 900, 400)
    end
    # A system font by name: the platform's font directories searched (none need exist).
    found = Fugl.FreeType.Abstraction.findfont("sans")
    println(Core.stdout, "rendered the zoo into ", output, "; a sans font: ",
        found === nothing ? "none" : Fugl.FreeType.Abstraction.fontname(found))
    return 0
end
