using Test
using Fugl

# The PDF backend renders the same view tree as the GL and SVG ones. What is worth testing is what
# is specific to PDF: that the container is well formed enough for a reader to open, that the page
# measures what it claims to, and that the embedded font makes the text come back out again.
#
# Structure is checked by parsing rather than by eye — a PDF that is subtly malformed opens in
# nothing at all, and the failure gives no hint which object was wrong.

"""
Every `(object number, byte offset)` pair the file's cross-reference table declares.

The xref is how a reader finds anything at all: each entry is a fixed 20-byte record giving the
offset of that object. One wrong offset makes the document unopenable, with an error naming
nothing useful — so it is worth checking against the file rather than trusting it.
"""
function xref_entries(bytes::Vector{UInt8})::Vector{Tuple{Int,Int}}
    text = String(copy(bytes))

    startxref = match(r"startxref\s+(\d+)", text)
    startxref === nothing && return Tuple{Int,Int}[]

    region = text[parse(Int, startxref.captures[1])+1:end]
    header = match(r"xref\s*\n0 (\d+)\s*\n", region)
    header === nothing && return Tuple{Int,Int}[]

    count = parse(Int, header.captures[1])
    entries_start = header.offset + length(header.match)

    result = Tuple{Int,Int}[]
    # Object 0 is the head of the free list and points nowhere, so it is skipped.
    for number in 1:(count-1)
        first_byte = entries_start + 20 * number
        first_byte + 19 > length(region) && break
        offset = tryparse(Int, strip(region[first_byte:first_byte+9]))
        offset === nothing && continue
        push!(result, (number, offset))
    end
    return result
end

"""
The page's content stream, located through `/Contents` rather than by taking the first `stream` in
the file.

This matters more than it looks: an uncompressed document also carries the font's binary, in which
arbitrary bytes spell `q`, `Q` and things that look like exponent notation. Checks that scan the
whole file for operators find those and report failures that are not there.
"""
function content_stream(bytes::Vector{UInt8})::String
    text = String(copy(bytes))
    number = parse(Int, match(r"/Contents (\d+) 0 R", text).captures[1])
    marker = "\n$(number) 0 obj\n"
    start = findfirst(marker, text)
    start === nothing && return ""
    # `s` so `.` spans newlines, rather than the `(?:.|\n)*?` this used to be: an alternation per
    # character backtracks, and PCRE's JIT stack runs out on a content stream of any size — which a
    # page with a few hundred filled paths on it is.
    body = match(r"stream\n(.*?)\nendstream"s, text[last(start):end])
    return body === nothing ? "" : String(body.captures[1])
end

@testset "PDF backend" begin
    zoo_pdf = Fugl.render_pdf(Fugl.component_zoo; width=1280.0f0, height=800.0f0)

    @testset "produces a document a reader can open" begin
        text = String(copy(zoo_pdf))
        @test startswith(text, "%PDF-1.")
        @test occursin("%%EOF", text)
        @test occursin("/Type /Catalog", text)
        @test occursin("/Type /Page", text)
        @test occursin("/MediaBox [0 0 1280 800]", text)
    end

    @testset "the xref table points where it says" begin
        text = String(copy(zoo_pdf))
        entries = xref_entries(zoo_pdf)
        @test !isempty(entries)

        # Each offset must land exactly on that object's header. This is the check that catches an
        # off-by-one in the table, which is otherwise invisible until a reader refuses the file.
        # Compared as bytes, not as a String: the embedded font is arbitrary binary, so the file
        # is not valid UTF-8 and character indexing does not line up with byte offsets.
        for (number, offset) in entries
            expected = Vector{UInt8}(codeunits("$(number) 0 obj"))
            @test zoo_pdf[offset+1:offset+length(expected)] == expected
        end

        # And the object the trailer calls the catalog really is one.
        root = match(r"/Root (\d+) 0 R", text)
        @test root !== nothing
        root_number = parse(Int, root.captures[1])
        root_offset = only(offset for (number, offset) in entries if number == root_number)
        catalog = String(zoo_pdf[root_offset+1:min(root_offset + 120, length(zoo_pdf))])
        @test occursin("/Type /Catalog", catalog)
    end

    @testset "content is compressed" begin
        @test occursin("/FlateDecode", String(copy(zoo_pdf)))
    end

    @testset "the font is embedded, and text can be read back" begin
        text = String(copy(zoo_pdf))
        # A composite font addressed by glyph index: the arrangement with no alphabet to fall
        # outside of, which is what lets the app's Greek and arrows survive.
        @test occursin("/Subtype /Type0", text)
        @test occursin("/Encoding /Identity-H", text)
        @test occursin("/Subtype /CIDFontType2", text)
        @test occursin("/FontFile2", text)
        # Without this a reader has glyph numbers and no idea what letters they are, so the text
        # looks right, copies out as mojibake, and cannot be searched.
        @test occursin("/ToUnicode", text)
    end

    @testset "the previous backend is restored" begin
        @test Fugl.current_backend() isa GLBackend
        @test Fugl.gl_active()
    end

    @testset "a physical page size is honoured" begin
        # 297 mm at 72 points to the inch is 841.89pt — A4 landscape, as a print system measures it.
        sized = Fugl.render_pdf(
            () -> Fugl.Container(Fugl.TextLabel("sheet"));
            width=1188.0f0, height=840.0f0,
            page_width_mm=297.0f0, page_height_mm=210.0f0
        )
        text = String(copy(sized))
        @test occursin(r"/MediaBox \[0 0 841\.\d+ 595\.\d+\]", text)
    end

    @testset "geometry and colour reach the content stream" begin
        # The content stream is compressed, so it is checked with compression off rather than by
        # searching bytes that are not there to find.
        plain = String(copy(Fugl.render_pdf(
            () -> Fugl.Container(
                Fugl.TextLabel("body");
                style=Fugl.ContainerStyle(background_color=Fugl.Vec4f(1.0, 0.0, 0.0, 1.0))
            );
            width=200.0f0, height=100.0f0, compress=false
        )))

        @test occursin("1 0 0 rg", plain)     # the red fill
        @test occursin("BT", plain)           # a text object
        @test occursin("Tj", plain)           # glyphs actually shown
        @test occursin(" re", plain)          # a rectangle
    end

    @testset "a gradient rectangle becomes an axial shading" begin
        # Drawn straight through the backend: nothing in the zoo draws a gradient (the colour
        # picker does), so the zoo renders above never reach this path.
        document = Fugl.PDFDocument(100.0f0, 50.0f0; compress=false)
        corners = Fugl.RectangleCorners(Fugl.Point2f(10, 10), Fugl.Point2f(10, 40),
            Fugl.Point2f(90, 40), Fugl.Point2f(90, 10))
        red, blue = Fugl.Vec4f(1, 0, 0, 1), Fugl.Vec4f(0, 0, 1, 1)
        Fugl.draw_gradient_rectangle(Fugl.PDFBackend(document), corners, (red, red, blue, blue),
            Fugl.get_identity_matrix())
        text = String(Fugl.pdf_bytes(document))

        @test occursin("/ShadingType 2", text)
        @test occursin(r"/Coords \[10 10 90 10\] /Function \d+ 0 R", text)
    end

    @testset "the graphics state stack is balanced" begin
        # An unbalanced `q`/`Q` is the failure that makes a content stream invalid, and it cannot be
        # seen by reading the file. The depth is walked rather than counted so a stream that closes
        # more than it opens — briefly negative but even at the end — is caught too.
        body = content_stream(Fugl.render_pdf(Fugl.component_zoo;
            width=800.0f0, height=600.0f0, compress=false))
        @test !isempty(body)

        depth = 0
        lowest = 0
        for line in split(body, "\n")
            line == "q" && (depth += 1)
            line == "Q" && (depth -= 1)
            lowest = min(lowest, depth)
        end
        @test depth == 0
        @test lowest == 0
    end

    @testset "numbers never use exponent notation" begin
        # PDF's parser rejects `3.0e8`, and one of them anywhere makes the content stream
        # unreadable from that point on.
        @test Fugl.pdf_number(-3.0e8) == "-300000000"
        @test Fugl.pdf_number(1.5e-5) == "0"
        @test Fugl.pdf_number(0.5) == "0.5"
        @test Fugl.pdf_number(Inf) == "0"

        # Glyphs are shown as hex strings, in which `<04E0>` reads as exponent notation to any
        # regex looking for one. They are dropped before the check rather than the check being
        # loosened, so a real `3.0e8` in a coordinate still fails it.
        body = content_stream(Fugl.render_pdf(Fugl.component_zoo;
            width=800.0f0, height=600.0f0, compress=false))
        operators = replace(body, r"<[0-9A-Fa-f]*>" => "")
        @test !occursin(r"\d[eE][-+]?\d", operators)
    end

    @testset "save_pdf writes the document" begin
        path = joinpath(mktempdir(), "zoo.pdf")
        @test Fugl.save_pdf(path, Fugl.component_zoo; width=640.0f0, height=480.0f0) == path
        @test startswith(String(read(path)), "%PDF-1.")
    end

    Fugl.reset_all_caches!()
end
