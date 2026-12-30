"""
Open a clipped group.

The scissor rect arrives in absolute device pixels measured from the *bottom* of the viewport,
because that is what `glScissor` takes. SVG user space is points measured from the top, so the
rect is divided by the device scale and its y flipped through the viewport height.

The group is emitted wherever drawing currently is — possibly inside one or more transform groups
— while the rect is in page space, so it is mapped back through the inverse of the accumulated
transform. Under a pure translate/scale that is exact; a rotated group has no axis-aligned
preimage, so the clip becomes the transformed quad, which is the same region.

Nesting is not re-intersected here: `push_scissor!` has already intersected the rect with its
enclosing region, and nested `clip-path` groups intersect in SVG anyway.
"""
function begin_clip(backend::SVGBackend, rect::Union{Tuple{Int32,Int32,Int32,Int32},Nothing})
    doc = backend.document

    if rect === nothing
        open_group!(doc, AFFINE_IDENTITY, "")
        return nothing
    end

    scale = doc.pixels_per_point > 0.0f0 ? doc.pixels_per_point : 1.0f0
    pixel_x, pixel_y, pixel_width, pixel_height = rect

    x = Float32(pixel_x) / scale
    width = Float32(pixel_width) / scale
    height = Float32(pixel_height) / scale
    y = (doc.viewport_height_px - Float32(pixel_y) - Float32(pixel_height)) / scale

    to_local = affine_inverse(current_transform(doc))
    corners = (
        affine_apply(to_local, x, y),
        affine_apply(to_local, x + width, y),
        affine_apply(to_local, x + width, y + height),
        affine_apply(to_local, x, y + height),
    )

    clip_id = next_id!(doc, "clip")
    print(doc.defs, string("<clipPath id=", '"', clip_id, '"', ">",
        "<polygon points=", '"', points_attribute(corners), '"', "/></clipPath>\n"))

    open_group!(doc, AFFINE_IDENTITY, string(" clip-path=", '"', "url(#", clip_id, ")", '"'))
    return nothing
end

function begin_local_clip(backend::SVGBackend, rect::Rectangle)
    doc = backend.document
    clip_id = next_id!(doc, "clip")
    print(doc.defs, string("<clipPath id=", '"', clip_id, '"', "><rect x=", '"', svg_number(rect.x),
        '"', " y=", '"', svg_number(rect.y), '"', " width=", '"', svg_number(rect.width),
        '"', " height=", '"', svg_number(rect.height), '"', "/></clipPath>\n"))

    open_group!(doc, AFFINE_IDENTITY, string(" clip-path=", '"', "url(#", clip_id, ")", '"'))
    return nothing
end

"""
Open a `<g>`, recording the transform it adds so nested clips can be placed correctly.

`transform` is the group's own local -> parent affine; what is pushed is its composition with the
enclosing groups, i.e. local -> page.
"""
function open_group!(doc::SVGDocument, transform::NTuple{6,Float32}, extra_attributes::AbstractString)
    push!(doc.transforms, affine_compose(current_transform(doc), transform))
    doc.open_groups += 1

    attribute = transform == AFFINE_IDENTITY ? "" :
                string(" transform=", '"', "matrix(",
        join((svg_number(component) for component in transform), ","), ")", '"')

    emit!(doc, string("<g", attribute, extra_attributes, ">\n"))
    return nothing
end

function end_clip(backend::SVGBackend)
    doc = backend.document
    doc.open_groups <= 0 && return nothing
    doc.open_groups -= 1
    isempty(doc.transforms) || pop!(doc.transforms)
    emit!(doc, "</g>\n")
    return nothing
end

function begin_group(backend::SVGBackend, transform::NTuple{6,Float32})
    open_group!(backend.document, transform, "")
    return nothing
end

end_group(backend::SVGBackend) = end_clip(backend)

"""
    svg_string(doc::SVGDocument)::String

Assemble the finished document.

Any group left open by an unbalanced scissor push is closed here rather than being allowed to
produce malformed XML — a component that leaks a scissor push already warns on the way out.
"""
function svg_string(doc::SVGDocument)::String
    # Read the buffers without draining them, so a document can be serialized more than once.
    buffer_contents(buffer::IOBuffer) = String(@view buffer.data[1:buffer.size])

    closed = IOBuffer()
    write(closed, buffer_contents(doc.body))
    for _ in 1:doc.open_groups
        write(closed, "</g>\n")   # not `"</g>\n"^n`: its `repeat` is not compiled by `juliac --trim`
    end
    body = String(take!(closed))
    defs = buffer_contents(doc.defs)

    # The stylesheet shares the <defs> block with the generated clip paths and gradients, so a
    # document that needs neither still gets no empty element.
    stylesheet = join(filter(!isempty, [embedded_font_faces(doc), doc.stylesheet]), "\n")
    styled_defs = isempty(stylesheet) ? defs : string("<style>\n", stylesheet, "\n</style>\n", defs)

    return string(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n",
        "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" ",
        "width=\"", svg_number(doc.output_width), doc.units,
        "\" height=\"", svg_number(doc.output_height), doc.units,
        "\" viewBox=\"0 0 ", svg_number(doc.width_points), " ", svg_number(doc.height_points), "\">\n",
        isempty(styled_defs) ? "" : string("<defs>\n", styled_defs, "</defs>\n"),
        body,
        "</svg>\n")
end

"""
    render_svg(ui_function; width=1280f0, height=800f0, freetype=true)::String

Build and serialize one frame of `ui_function` as an SVG document.

This is `render_headless` with [`SVGBackend`](@ref) in place of `NullBackend`: no OpenGL context
and no window are involved, the same `interpret_view` pass runs, and the drawing primitives write
shapes instead of issuing GL calls. Because it is the real render path, every component exports
without knowing that SVG exists — including components added later.

```julia
open("sheet.svg", "w") do io
    write(io, render_svg(() -> my_sheet(); width=800f0, height=600f0))
end
```

# What does not survive the trip

- **Images.** `Image` and any component drawing a textured quad go through `GL.Texture`,
  which needs a live context; without one there is no texture and nothing is emitted. Colormapped
  plot data is the exception — it has a CPU path and is embedded as a PNG.
- **Anti-aliasing widths.** A vector renderer resolves its own edges, so these are dropped.
- **Per-point gradients along a line.** SVG strokes one colour per path; a batched line takes the
  colour of its first point.

Text is emitted as real `<text>`, selectable and searchable, positioned glyph by glyph from
Fugl's own metrics so it lands where the layout put it even if the viewer substitutes the font
(see [`glyph_x_positions`](@ref)).

# Units and embedded fonts

`units` is a suffix for the root `width`/`height`, and `output_width`/`output_height` are the
size the document declares itself to be in those units — by default the render size, so one user
unit is one of them.

Giving an output size *different* from the render size is what lets a drawing be rendered at a
useful resolution and still declare its true physical size: the `viewBox` keeps the render
extent, the root says `210mm`, and the viewer scales one onto the other. That matters whenever a
component's stroke widths are specified in screen pixels — rendering a 210 mm sheet into a
210-unit document would make a 2-pixel gridline 2 mm wide.

`embed_fonts` embeds the faces the text was drawn in, each as a subset of the glyphs drawn (an
`@font-face` holding a base64 WOFF), so the file does not depend on the reader having the font
installed. `stylesheet` is CSS dropped verbatim into the document's `<defs>`, after the faces.

`text_as_outlines` writes text as shapes instead: each glyph drawn is defined once as a path and
used wherever it stands, so every renderer draws the same letters with no font at all — including
those that ignore an embedded one, as librsvg and macOS previews do. The text is then no longer
selectable or searchable. A face without outlines (a bitmap font) is still written as text.
"""
function render_svg(
    ui_function::F;
    width::Float32=1280.0f0,
    height::Float32=800.0f0,
    freetype::Bool=true,
    units::AbstractString="",
    output_width::Union{Float32,Nothing}=nothing,
    output_height::Union{Float32,Nothing}=nothing,
    stylesheet::AbstractString="",
    embed_fonts::Bool=false,
    text_as_outlines::Bool=false
)::String where {F<:Function}  # `F`: an argument only passed on (here to a closure) is compiled for `Function` otherwise
    saved_dpi_scaling = CURRENT_DPI_SCALING[]
    saved_freetype = FREETYPE_ENABLED[]
    saved_gl_state = snapshot_gl_state()
    FREETYPE_ENABLED[] = freetype

    # Points and pixels are deliberately 1:1: the document is measured in points, and a device
    # scale would only add a factor to undo on the way out.
    document = SVGDocument(width, height; pixels_per_point=1.0f0, viewport_height_px=height,
        output_width=output_width === nothing ? width : output_width,
        output_height=output_height === nothing ? height : output_height,
        units=units, stylesheet=stylesheet, embed_fonts=embed_fonts,
        text_as_outlines=text_as_outlines)

    try
        with_backend(SVGBackend(document)) do
            dpi_scaling = create_dpi_scaling_ref()
            update_dpi_scaling!(dpi_scaling, round(Int, width), round(Int, height), round(Int, width), round(Int, height))
            set_current_dpi_scaling!(dpi_scaling)

            initialize_gl_state_headless!(Int32(round(width)), Int32(round(height)))
            reset_input_clip!()

            projection_matrix = get_orthographic_matrix(0.0f0, width, height, 0.0f0, -1.0f0, 1.0f0)

            root_view::AbstractView = ui_function()
            interpret_view(
                root_view,
                0.0f0, 0.0f0, width, height,
                projection_matrix,
                Point2f(-1.0f0, -1.0f0),
                Size(width, height)
            )
            render_overlays()
        end
    finally
        FREETYPE_ENABLED[] = saved_freetype
        CURRENT_DPI_SCALING[] = saved_dpi_scaling
        restore_gl_state!(saved_gl_state)
    end

    return svg_string(document)
end

"""
    save_svg(path::AbstractString, ui_function::Function; kwargs...)

Write one frame of `ui_function` to `path` as SVG. Keyword arguments are [`render_svg`](@ref)'s.
"""
function save_svg(path::AbstractString, ui_function::F; kwargs...) where {F<:Function}
    open(path, "w") do io
        write(io, render_svg(ui_function; kwargs...))
    end
    return path
end
