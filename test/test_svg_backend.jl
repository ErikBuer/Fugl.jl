using Test
using Fugl

# The SVG backend renders the same view tree as the GL one, so the value of these tests is that
# they run the *whole* component zoo through it: a component added later that draws in a way SVG
# cannot express shows up here as malformed or empty output, not as a surprise at export time.

"""
Count non-overlapping occurrences of `needle` in `haystack`.
"""
occurrence_count(haystack::AbstractString, needle::Regex) = count(_ -> true, eachmatch(needle, haystack))

"""
A view that embeds a subtree through `embed_scaled_view`, the way a zoomable canvas does.

Nothing in Fugl itself calls it, so the export path needs a stand-in to exercise.
"""
struct EmbeddedScaleProbe <: Fugl.AbstractView end

function Fugl.interpret_view(::EmbeddedScaleProbe, x::Float32, y::Float32, width::Float32,
    height::Float32, projection_matrix::Fugl.Mat4{Float32}, cursor_position::Fugl.Point2f,
    window_size::Fugl.Size)

    Fugl.embed_scaled_view(
        Fugl.Container(Fugl.TextLabel("probe text")),
        50.0f0, 60.0f0, 100.0f0, 80.0f0, 2.0f0, projection_matrix;
        cursor_position=cursor_position, window_size=window_size
    )
end

"""
A view embedding a *scissoring* subtree through `embed_scaled_view`.

A plot clips its own area, so this is the combination that catches a clip rectangle being placed
in page coordinates while the group it sits in is already transformed.
"""
struct ClippedScaleProbe <: Fugl.AbstractView end

function Fugl.interpret_view(::ClippedScaleProbe, x::Float32, y::Float32, width::Float32,
    height::Float32, projection_matrix::Fugl.Mat4{Float32}, cursor_position::Fugl.Point2f,
    window_size::Fugl.Size)

    plot = Plot(
        AbstractPlotElement[LinePlotElement(Float32[0, 1, 2]; x_data=Float32[0, 1, 2])],
        PlotStyle(), PlotState()
    )
    Fugl.embed_scaled_view(plot, 50.0f0, 60.0f0, 100.0f0, 80.0f0, 2.0f0, projection_matrix;
        cursor_position=cursor_position, window_size=window_size)
end

@testset "SVG backend" begin
    zoo_svg = Fugl.render_svg(Fugl.component_zoo; width=1280.0f0, height=800.0f0)

    @testset "produces a well-formed document" begin
        @test startswith(zoo_svg, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        @test occursin("<svg xmlns=\"http://www.w3.org/2000/svg\"", zoo_svg)
        @test occursin("viewBox=\"0 0 1280 800\"", zoo_svg)
        @test endswith(zoo_svg, "</svg>\n")
    end

    @testset "every group is closed" begin
        # An unbalanced clip or transform group is the failure mode that makes a document open in
        # nothing, and it cannot be seen by eye in a file this size.
        @test occurrence_count(zoo_svg, r"<g[ >]") == occurrence_count(zoo_svg, r"</g>")
    end

    @testset "the zoo actually drew something" begin
        @test occurrence_count(zoo_svg, r"<rect") > 0
        @test occurrence_count(zoo_svg, r"<text") > 0
        @test occurrence_count(zoo_svg, r"<polyline") > 0
    end

    @testset "text is emitted as text, not as outlines" begin
        # The point of a vector export is selectable, searchable text. If the glyph-atlas path
        # ever became the default again this would still pass on shape count but not here.
        @test occursin("<text ", zoo_svg)
        @test occursin("font-family=", zoo_svg)
    end

    @testset "the previous backend is restored" begin
        @test Fugl.current_backend() isa GLBackend
        @test Fugl.gl_active()
    end

    @testset "framebuffer-cached components render in place" begin
        # Plot, Rotate, TextBox and friends normally rasterize into an offscreen framebuffer and
        # blit it. Under a vector backend they must draw at their real position instead — if that
        # branch were missed the content would pile up at the document origin.
        state = PlotState()
        elements = AbstractPlotElement[
            LinePlotElement(Float32[0, 1, 2, 3]; x_data=Float32[0, 1, 2, 3])
        ]
        plot = Plot(elements, PlotStyle(), state)

        offset_svg = Fugl.render_svg(
            () -> Fugl.Column([Fugl.Container(Fugl.TextLabel("header")), plot]);
            width=400.0f0, height=400.0f0
        )

        # The plot occupies the lower half, so its trace cannot be sitting at the top-left.
        trace_points = collect(eachmatch(r"<polyline points=\"([^\"]+)\"", offset_svg))
        @test !isempty(trace_points)
        y_values = Float32[]
        for match in trace_points, pair in split(match.captures[1], ' ')
            push!(y_values, parse(Float32, split(pair, ',')[2]))
        end
        @test maximum(y_values) > 200.0f0
    end

    @testset "rotation becomes a transform, not a texture" begin
        rotated_svg = Fugl.render_svg(
            () -> Fugl.Rotate(Fugl.Container(Fugl.TextLabel("turned")); rotation_degrees=30.0f0);
            width=300.0f0, height=300.0f0
        )
        # Data-space rotation is CCW while SVG's is CW, so the emitted angle is negated.
        @test occursin("matrix(", rotated_svg)
        @test occursin("turned", rotated_svg)
    end

    @testset "a text run is anchored and measured, not positioned glyph by glyph" begin
        # SVG's `x` attribute accepts a list of per-glyph positions, and Fugl knows them — but
        # MuPDF and other partial renderers ignore a multi-value `x` and fall back to zero, which
        # piles every label against the document's left edge. The run carries a single origin and
        # a `textLength` instead, which is far more widely implemented and degrades to "right
        # place, natural spacing" rather than to "wrong place".
        text_svg = Fugl.render_svg(
            () -> Fugl.Container(Fugl.TextLabel("positioned"));
            width=300.0f0, height=100.0f0
        )

        origins = collect(eachmatch(r"<text x=\"([^\"]+)\"", text_svg))
        @test !isempty(origins)
        for origin in origins
            @test !occursin(' ', origin.captures[1])   # one number, never a list
        end
        @test occursin("textLength=", text_svg)
        @test occursin("lengthAdjust=\"spacing\"", text_svg)
    end

    @testset "a bitmap image is embedded" begin
        pixels = fill(Fugl.RGBA{Fugl.N0f8}(1, 0, 0, 1), 4, 8)
        image_svg = Fugl.render_svg(() -> Fugl.Image(pixels); width=200.0f0, height=200.0f0)
        @test occursin("<image", image_svg)
    end

    @testset "colors carry their alpha separately" begin
        translucent_svg = Fugl.render_svg(
            () -> Fugl.Container(
                Fugl.EmptyView();
                style=Fugl.ContainerStyle(background_color=Fugl.Vec4f(1.0, 0.0, 0.0, 0.5))
            );
            width=100.0f0, height=100.0f0
        )
        @test occursin("rgb(255,0,0)", translucent_svg)
        @test occursin("fill-opacity=\"0.5\"", translucent_svg)
    end

    @testset "special characters are escaped" begin
        escaped_svg = Fugl.render_svg(
            () -> Fugl.Container(Fugl.TextLabel("a < b & c > d"));
            width=300.0f0, height=100.0f0
        )
        @test occursin("a &lt; b &amp; c &gt; d", escaped_svg)
    end

    @testset "every plot element type emits geometry" begin
        # Each of these reaches a different primitive, and three of them (stems, triangle
        # markers, heatmaps) are not in the component zoo — the paths that pass points as tuples
        # rather than vectors used to be reachable only from here.
        state = PlotState()
        x = Float32[0, 1, 2, 3, 4]
        elements = AbstractPlotElement[
            LinePlotElement(Float32[0, 1, 0, 1, 0]; x_data=x),
            ScatterPlotElement(Float32[1, 2, 1, 2, 1]; x_data=x, marker_type=Fugl.TRIANGLE),
            StemPlotElement(Float32[2, 1, 2, 1, 2]; x_data=x),
            HeatmapElement(Float32[i * j for i in 1:4, j in 1:6]; x_range=(0, 4), y_range=(0, 3)),
        ]

        elements_svg = Fugl.render_svg(
            () -> Plot(elements, PlotStyle(), state);
            width=500.0f0, height=400.0f0
        )

        @test occurrence_count(elements_svg, r"<polyline") > 0   # line and stems
        @test occurrence_count(elements_svg, r"<polygon") > 0    # triangle markers
        @test occurrence_count(elements_svg, r"<image") == 1     # heatmap
        @test occursin("data:image/png;base64,", elements_svg)
        @test occurrence_count(elements_svg, r"<g[ >]") == occurrence_count(elements_svg, r"</g>")
    end

    @testset "colormapped data keeps the orientation it has on screen" begin
        # The GL path hands the matrix to `GL.Texture`, which passes `size(data)` to
        # `glTexImage2D` as `(width, height)` — so the *first* dimension is x, the transpose of how
        # a matrix reads as a picture. Getting this backwards exports a heatmap rotated a quarter
        # turn, which nothing else in the pipeline would catch.
        varies_in_x = Float32[(x - 1) / 3 for x in 1:4, y in 1:12]
        image = Fugl.colormap_image(varies_in_x, :viridis, (1.0f0, 0.0f0, 1.0f0, 1.0f0),
            0.0f0, 0.0f0, 1.0f0, 1.0f0)

        # Julia images are (rows, columns) = (height, width): 4 wide by 12 tall.
        @test size(image) == (12, 4)
        @test image[1, 1] != image[1, end]     # varies along x, across a row
        @test image[1, 1] == image[end, 1]     # constant along y, down a column

        varies_in_y = Float32[(y - 1) / 11 for x in 1:4, y in 1:12]
        image_y = Fugl.colormap_image(varies_in_y, :viridis, (1.0f0, 0.0f0, 1.0f0, 1.0f0),
            0.0f0, 0.0f0, 1.0f0, 1.0f0)
        @test image_y[1, 1] == image_y[1, end]
        @test image_y[1, 1] != image_y[end, 1]

        # The quad's bottom-left corner takes the smallest texture y, so the second index grows
        # upward on screen: the maximum belongs in the top row, not the bottom.
        brightest_red = Fugl.colormap_color(:viridis, 1.0f0)[1]
        @test abs(Float32(image_y[1, 1].r) - brightest_red) < 0.01f0
    end

    @testset "a trace already on the GPU still exports" begin
        # The bug this guards: stems, markers and traces skip rebuilding their CPU points when the
        # GPU already holds the geometry, by passing an *empty* point vector and letting the draw
        # call bind the resident buffer. A vector backend has no such buffer, so it drew nothing —
        # and only for plots that had been on screen, which is why a fresh test process never saw
        # it and the running app exported blank plots.
        x = Float32[0, 1, 2, 3, 4]
        y = Float32[0.2, 0.8, 0.4, 0.9, 0.3]
        elements = AbstractPlotElement[
            StemPlotElement(y; x_data=x),
            LinePlotElement(y; x_data=x),
            ScatterPlotElement(y; x_data=x),
        ]
        render() = Fugl.render_svg(() -> Plot(elements, PlotStyle(), PlotState());
            width=400.0f0, height=300.0f0)

        before = render()

        # Stand in for a GL session having already uploaded every one of those traces. The values
        # are never read — residency is all the shortcut checks.
        keys = UInt[
            Fugl.stem_segment_key(x, y, 0.0f0),
            Fugl.marker_point_key(x, y),
            Fugl.polyline_data_hash(x, y),
        ]
        saved = copy(Fugl._polyline_buffers)
        try
            for key in keys
                Fugl._polyline_buffers[key] = Fugl.PolylineBuffer(
                    UInt32(0), UInt32(0), Int32(0), Int32(2), Fugl.CONNECTED_POLYLINE, 0, Int64(0))
            end
            after = render()

            # Identical output either way: what the GPU happens to be holding must not change what
            # a document contains.
            @test occurrence_count(after, r"<polyline") == occurrence_count(before, r"<polyline")
            @test occurrence_count(after, r"<circle") == occurrence_count(before, r"<circle")
            @test occurrence_count(after, r"<polyline") > 0
            @test occurrence_count(after, r"<circle") > 0
        finally
            empty!(Fugl._polyline_buffers)
            merge!(Fugl._polyline_buffers, saved)
        end
    end

    @testset "a cross marker is two round-ended strokes in its border colour" begin
        # Against the same plot with an invisible trace in its place, so the axes' own lines cancel out.
        plot_svg(marker_type, border_width) = Fugl.render_svg(
            () -> Plot(
                AbstractPlotElement[ScatterPlotElement(Float32[1, 2, 1]; x_data=Float32[0, 1, 2],
                    marker_type=marker_type, border_width=border_width)],
                PlotStyle(), PlotState()
            );
            width=300.0f0, height=200.0f0
        )
        cross_svg, bare_svg = plot_svg(Fugl.CROSS, 2.0f0), plot_svg(Fugl.CROSS, 0.0f0)
        strokes(svg) = occurrence_count(svg, r"<polyline[^>]*stroke-linecap=\"round\"")
        @test strokes(cross_svg) - strokes(bare_svg) == 6
        @test occurrence_count(cross_svg, r"<circle|<polygon") == occurrence_count(bare_svg, r"<circle|<polygon")
    end

    @testset "dashed lines carry a dash pattern" begin
        dashed_svg = Fugl.render_svg(
            () -> Plot(
                AbstractPlotElement[LinePlotElement(Float32[0, 1, 2]; x_data=Float32[0, 1, 2],
                    line_style=Fugl.DASH)],
                PlotStyle(), PlotState()
            );
            width=300.0f0, height=200.0f0
        )
        @test occursin("stroke-dasharray=", dashed_svg)
    end

    @testset "an embedded scaled subtree becomes one transform group" begin
        # This is the zoomable-canvas path. Two things must hold: the subtree's local coordinates
        # are placed by a transform rather than by a projection the document never sees, and the
        # framebuffer warm pass does not emit the whole subtree a second time.
        scaled_svg = Fugl.render_svg(
            () -> EmbeddedScaleProbe();
            width=400.0f0, height=400.0f0
        )
        @test occursin("matrix(2,0,0,2,50,60)", scaled_svg)
        # The container wraps the label, so the two words land as separate <text> runs.
        @test occurrence_count(scaled_svg, r">probe<") == 1
        @test occurrence_count(scaled_svg, r">text<") == 1
        @test occurrence_count(scaled_svg, r"<g[ >]") == occurrence_count(scaled_svg, r"</g>")
    end

    @testset "a clip inside a transform group is placed in local coordinates" begin
        # The clip rect comes from the scissor stack in page pixels, but it is emitted inside the
        # embedding group's transform. Without mapping it back through that transform it would be
        # scaled and translated a second time, and the plot would clip the wrong region.
        clipped_svg = Fugl.render_svg(() -> ClippedScaleProbe(); width=400.0f0, height=400.0f0)

        clips = collect(eachmatch(
            r"<clipPath[^>]*><rect x=\"([^\"]+)\" y=\"([^\"]+)\" width=\"([^\"]+)\" height=\"([^\"]+)\"",
            clipped_svg))
        @test !isempty(clips)

        # The subtree is 100x80 in its own units. A clip left in page space would carry the
        # doubled size and the (50, 60) offset, so it would run well past that.
        for clip in clips
            clip_x, clip_y, clip_width, clip_height = parse.(Float32, clip.captures)
            @test 0.0f0 <= clip_x <= 100.0f0
            @test 0.0f0 <= clip_y <= 80.0f0
            @test clip_x + clip_width <= 100.0f0
            @test clip_y + clip_height <= 80.0f0
        end
    end

    @testset "a polar plot's counter-clockwise angle is counter-clockwise as drawn" begin
        # A point at θ = π/2 sits above the centre and one at −π/2 below it — in y-down space, a
        # smaller y. It once drew them the other way round.
        polar_svg = Fugl.render_svg(
            () -> PolarPlot(AbstractPlotElement[PolarScatter([1.0, 1.0], [π / 2, -π / 2])], PolarStyle(),
                PolarState(; r_max=1.5f0, auto_scale_r=false));
            width=300.0f0, height=300.0f0
        )
        up, down = [parse(Float64, m[1]) for m in eachmatch(r"<circle [^>]*cy=\"([-0-9.]+)\"", polar_svg)]
        @test up < down
    end

    @testset "rotation turns the same way it does on screen" begin
        # A CCW angle in data space is CW in this y-down drawing space, so the matrix must carry
        # the negated rotation: cos(-30), sin(-30) = 0.866, -0.5.
        turned = Fugl.affine_rotate(-30.0f0)
        @test turned[1] ≈ 0.866f0 atol = 1.0f-3
        @test turned[2] ≈ -0.5f0 atol = 1.0f-3
    end

    @testset "an embedded font holds the glyphs drawn, at their own numbers, and no others" begin
        font = Fugl.get_default_font()
        characters = Dict(c => Fugl.font_glyph_index(font, c) for c in "Ab⁻¹")
        subset = Fugl.subset_truetype(Fugl.font_file_bytes(font), values(characters);
            characters=characters)

        tables = Fugl.truetype_tables(subset)
        drawn = [g - 1 for (g, range) in enumerate(Fugl.glyph_ranges(tables)) if !isempty(range)]
        @test Set(drawn) == Set([0; collect(values(characters))])

        # FreeType reads the subset, and its character map leads to the original glyph numbers.
        path = joinpath(mktempdir(), "subset.ttf")
        write(path, subset)
        reread = Fugl.Abstraction.FTFont(path)
        @test all(Int(Fugl.Abstraction.glyph_index(reread, c)) == g for (c, g) in characters)
        @test length(Fugl.woff_file(subset)) < length(subset)

        svg = Fugl.render_svg(() -> Fugl.TextLabel("Ab"); width=200.0f0, height=60.0f0, embed_fonts=true)
        @test occursin("data:font/woff;base64,", svg)
    end

    @testset "text as outlines: each glyph a path once, placed by Fugl's layout, and no font" begin
        render(ui; kwargs...) = Fugl.render_svg(ui; width=300.0f0, height=60.0f0, kwargs...)
        # At 20 pt the face's advance is a whole 12 px, so text read back at the font's own advances
        # sits where Fugl's layout, whose advances are whole pixels, puts it.
        ui() = Fugl.TextLabel("ab ba"; style=Fugl.TextStyle(size_points=20))
        svg = render(ui; text_as_outlines=true, embed_fonts=true)
        @test !occursin("<text", svg) && !occursin("font", svg)
        @test occurrence_count(svg, r"<path id=\"glyph") == 2
        @test occurrence_count(svg, r"<use ") == 4  # The space draws nothing.

        # Read back, the glyphs cover what the same run covers as text in the same font.
        ink(document, font) =
            let shapes = Fugl.SVG.read_svg(document; font=font).shapes
                Fugl.SVG.svg_bounds(reduce(vcat, (s.subpaths for s in shapes)))
            end
        as_outlines = ink(svg, nothing)
        as_text = ink(render(ui), Fugl.DEFAULT_FONT_PATH[])
        @test all(isapprox.(as_outlines, as_text; atol=0.05))

        # A clip is read in the coordinates of its own element, so it stays outside the scaled group.
        font = Fugl.get_default_font()
        document = Fugl.SVGDocument(100.0f0, 50.0f0; text_as_outlines=true)
        Fugl.emit_text(document, font, "a", 10.0f0, 20.0f0, 16, Fugl.Vec4f(0, 0, 0, 1),
            Fugl.Rectangle(10.0f0, 5.0f0, 4.0f0, 20.0f0))
        @test occursin(r"<g clip-path=\"url\(#clip\d+\)\"><g transform=", Fugl.svg_string(document))

        # Without a face there are no outlines, and the line is still written.
        @test occursin("<text", render(() -> Fugl.TextLabel("ab"); text_as_outlines=true, freetype=false))

        zoo = Fugl.render_svg(Fugl.component_zoo; width=1280.0f0, height=800.0f0, text_as_outlines=true)
        @test !occursin("<text", zoo)
        ids = [m.captures[1] for m in eachmatch(r" id=\"([^\"]+)\"", zoo)]
        @test allunique(ids)
        @test all(m -> m.captures[1] in ids, eachmatch(r"<use xlink:href=\"#([^\"]+)\"", zoo))
    end

    @testset "save_svg writes the document" begin
        path = joinpath(mktempdir(), "zoo.svg")
        @test Fugl.save_svg(path, Fugl.component_zoo; width=640.0f0, height=480.0f0) == path
        @test occursin("</svg>", read(path, String))
    end

    Fugl.reset_all_caches!()
end
