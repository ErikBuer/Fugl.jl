# Highlights

Several components working together in one window: Markdown with a link and an image, sliders, a
3D plot of points, lines and arrows, and a line plot with its own settings panel (style, colour
and width per line), a marked peak, a shaded x-range and buttons exporting it to PDF, PNG and SVG.

```@example Highlights
using Fugl #hide
# The demo, without the line that opens its window. #hide
demo_file = joinpath(pkgdir(Fugl), "test", "highlight_demo.jl") #hide
demo_source = replace(read(demo_file, String), r"^Fugl\.run\(.*$"m => "") #hide
include_string(@__MODULE__, demo_source, demo_file) #hide
# Markdown reads its image in the background; wait for it, so the picture shows the logo. #hide
logo = normpath(joinpath(ASSETS, "julia_logo_small.png")) #hide
deadline = time() + 10 #hide
while Fugl.markdown_image(logo, nothing) === nothing && time() < deadline #hide
    sleep(0.05) #hide
end #hide
screenshot(MyApp, "highlights.svg", 1500, 760);
nothing #hide
```

![Highlights](highlights.svg)

Run it with `julia --project test/highlight_demo.jl`. The whole of it:

```@eval
using Fugl, Documenter
# The standard library's Markdown, through Documenter: Fugl exports a component of that name.
const MD = Documenter.Markdown
MD.MD(MD.Code("julia", read(joinpath(pkgdir(Fugl), "test", "highlight_demo.jl"), String)))
```
