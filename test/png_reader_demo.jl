# PNG reader demo: Fugl's own PNG decoder (`decode_png`) on a file of every kind — 1-bit grey,
# a palette with transparency, grey with alpha, RGBA, interlaced 16-bit RGB, keyed transparency —
# written by the demo itself, and on any PNG (or JPEG) dropped onto the window. The picture is
# drawn over a checkerboard, so its transparency shows; beside it, what the header says, the
# chunks the file holds and how long the decode took.
#
#   julia --project test/png_reader_demo.jl [file.png ...]
using Fugl
using Fugl: RGBA, N0f8

# --- Sample files, one of each kind --------------------------------------------------------------

crc32(data::Vector{UInt8}) = UInt32(ccall((:crc32, Fugl.libz), Culong, (Culong, Ptr{UInt8}, Cuint), 0, data, length(data)))

function png_chunk!(io::IOBuffer, type::String, data::Vector{UInt8})
    typed = vcat(Vector{UInt8}(codeunits(type)), data)
    write(io, hton(UInt32(length(data))), typed, hton(crc32(typed)))
end

"""One row of samples packed at `depth` bits, big-endian."""
function pack_samples(samples::Vector{Int}, depth::Int)::Vector{UInt8}
    depth == 8 && return UInt8.(samples)
    depth == 16 && return reduce(vcat, [UInt8[s>>8, s&0xff] for s in samples]; init=UInt8[])
    out, bits, n = UInt8[], 0, 0
    for s in samples
        bits, n = (bits << depth) | s, n + depth
        n == 8 && (push!(out, UInt8(bits)); bits=n = 0)
    end
    n > 0 && push!(out, UInt8(bits << (8 - n)))
    return out
end

const ADAM7 = ((0, 0, 8, 8), (0, 4, 8, 8), (4, 0, 8, 4), (0, 2, 4, 4), (2, 0, 4, 2), (0, 1, 2, 2), (1, 0, 2, 1))

"""
A PNG of `samples` (`samples[r, c]` the pixel's samples at the file's depth), every row unfiltered —
the decoder does not care, and this keeps the writer short.
"""
function write_png(path, samples::Matrix{Vector{Int}}, depth::Int, color_type::Int;
    interlaced=false, palette=UInt8[], trns=UInt8[])
    h, w = size(samples)
    row(r, columns) = vcat(0x00, pack_samples(reduce(vcat, [samples[r, c] for c in columns]), depth))
    data = UInt8[]
    if interlaced
        for (r0, c0, rs, cs) in ADAM7, r in (r0+1):rs:h
            c0 < w && append!(data, row(r, (c0+1):cs:w))
        end
    else
        for r in 1:h
            append!(data, row(r, 1:w))
        end
    end
    io = IOBuffer()
    write(io, Fugl.PNG_SIGNATURE)
    png_chunk!(io, "IHDR", vcat(reinterpret(UInt8, [hton(UInt32(w)), hton(UInt32(h))]),
        UInt8[depth, color_type, 0, 0, interlaced]))
    isempty(palette) || png_chunk!(io, "PLTE", palette)
    isempty(trns) || png_chunk!(io, "tRNS", trns)
    png_chunk!(io, "tEXt", Vector{UInt8}(codeunits("Software\0Fugl png_reader_demo.jl")))
    png_chunk!(io, "IDAT", Fugl.flate_compress(data))
    png_chunk!(io, "IEND", UInt8[])
    write(path, take!(io))
    return path
end

function write_samples(dir)::Vector{String}
    n = 128
    centre = (n + 1) / 2
    radius(r, c) = hypot(r - centre, c - centre) / (n / 2)
    angle(r, c) = atan(r - centre, c - centre)
    files = String[]

    # 1-bit grey: a moiré of rings.
    push!(files, write_png(joinpath(dir, "grey 1-bit.png"),
        [[isodd(floor(Int, 12 * radius(r, c)^2)) ? 1 : 0] for r in 1:n, c in 1:n], 1, 0))

    # 4-bit palette, half its entries translucent through tRNS.
    palette = UInt8[]
    for k in 0:15
        t = k / 15
        append!(palette, round.(UInt8, 255 .* (0.5 + 0.5cos(2π * t), 0.5 + 0.5cos(2π * (t - 1/3)), 0.5 + 0.5cos(2π * (t - 2/3)))))
    end
    trns = UInt8[iseven(k) ? 0xff : 0x60 for k in 0:7]   # entries 8–15 stay opaque
    push!(files, write_png(joinpath(dir, "palette 4-bit, tRNS.png"),
        [[clamp(floor(Int, 16 * radius(r, c)), 0, 15)] for r in 1:n, c in 1:n], 4, 3; palette, trns))

    # 8-bit grey with alpha: a soft spot.
    push!(files, write_png(joinpath(dir, "grey + alpha 8-bit.png"),
        [[round(Int, 255 * (c - 1) / (n - 1)), round(Int, 255 * clamp(1 - radius(r, c), 0, 1))] for r in 1:n, c in 1:n], 8, 4))

    # 8-bit RGBA from Fugl's own encoder: a colour wheel fading out.
    wheel = [
        begin
            a = angle(r, c)
            rgb = (0.5 + 0.5cos(a), 0.5 + 0.5cos(a - 2π / 3), 0.5 + 0.5cos(a + 2π / 3))
            alpha = clamp(1.5 - radius(r, c), 0, 1)
            RGBA{N0f8}(reinterpret.(N0f8, round.(UInt8, 255 .* (rgb..., alpha)))...)
        end for r in 1:n, c in 1:n
    ]
    path = joinpath(dir, "RGBA 8-bit (encode_png).png")
    write(path, Fugl.encode_png(wheel))
    push!(files, path)

    # 16-bit RGB, Adam7-interlaced: a smooth two-way gradient, more levels than 8 bits hold.
    push!(files, write_png(joinpath(dir, "RGB 16-bit, interlaced.png"),
        [[round(Int, 65535 * (c - 1) / (n - 1)), round(Int, 65535 * (r - 1) / (n - 1)), 40000] for r in 1:n, c in 1:n], 16, 2; interlaced=true))

    # 8-bit RGB with a tRNS key: every pixel of one colour is transparent — stripes with holes.
    key = [255, 0, 255]
    stripes = [isodd((r + c) ÷ 12) ? key : [30 + r, 120, 255 - c] for r in 1:n, c in 1:n]
    push!(files, write_png(joinpath(dir, "RGB 8-bit, tRNS key.png"), stripes, 8, 2;
        trns=reduce(vcat, [UInt8[0, k] for k in key])))
    return files
end

# --- Reading a file ------------------------------------------------------------------------------

struct LoadedFile
    path::String
    name::String
    details::Vector{String}
    display::Union{Nothing,Matrix{RGBA{N0f8}}}   # over a checkerboard
end

const COLOR_TYPES = Dict(0 => "grey", 2 => "RGB", 3 => "palette", 4 => "grey + alpha", 6 => "RGBA")

"""The picture laid over a checkerboard, so that what is transparent shows as such."""
function over_checkerboard(image::Matrix{RGBA{N0f8}})::Matrix{RGBA{N0f8}}
    h, w = size(image)
    square = max(4, max(h, w) ÷ 16)
    out = similar(image)
    for r in 1:h, c in 1:w
        p = image[r, c]
        back = iseven((r - 1) ÷ square + (c - 1) ÷ square) ? 0.80f0 : 0.55f0
        a = Float32(p.alpha)
        mix(v) = reinterpret(N0f8, round(UInt8, 255 * (a * Float32(v) + (1 - a) * back)))
        out[r, c] = RGBA{N0f8}(mix(p.r), mix(p.g), mix(p.b), reinterpret(N0f8, 0xff))
    end
    return out
end

"""The file's chunks, in order, as `TYPE (bytes)`, runs of one type folded together."""
function chunk_list(bytes::Vector{UInt8})::Vector{String}
    out = Tuple{String,Int,Int}[]   # type, count, total bytes
    position = 9
    while position + 11 <= length(bytes)
        len = Int(Fugl.png_read_u32(bytes, position))
        type = String(bytes[(position+4):(position+7)])
        if !isempty(out) && out[end][1] == type
            out[end] = (type, out[end][2] + 1, out[end][3] + len)
        else
            push!(out, (type, 1, len))
        end
        position += 12 + len
    end
    return [count > 1 ? "$type × $count  ($total bytes)" : "$type  ($total bytes)" for (type, count, total) in out]
end

function load(path::String)::LoadedFile
    name = basename(path)
    bytes = try
        read(path)
    catch e
        return LoadedFile(path, name, ["Could not read the file: $(sprint(showerror, e))"], nothing)
    end
    Fugl.decode_image(bytes)   # once to compile, so the time below is the decode's alone
    seconds = @elapsed image = Fugl.decode_image(bytes)
    details = String["$(length(bytes)) bytes"]
    if Fugl.is_png(bytes) && length(bytes) >= 33
        header = Fugl.png_read_header(bytes, 17)
        if header !== nothing
            push!(details, "$(header.width) × $(header.height), $(COLOR_TYPES[Int(header.color_type)]), " *
                "$(header.bit_depth) bits a sample, " * (header.interlaced ? "Adam7-interlaced" : "not interlaced"))
        end
    elseif Fugl.is_jpeg(bytes)
        push!(details, "JPEG (read by TurboJPEG)")
    end
    if image === nothing
        push!(details, "Not a picture Fugl reads, or damaged: decode_image gave nothing.")
        return LoadedFile(path, name, details, nothing)
    end
    push!(details, "Decoded in $(round(1000 * seconds, digits=2)) ms")
    Fugl.is_png(bytes) && (push!(details, ""); push!(details, "Chunks:"); append!(details, chunk_list(bytes)))
    return LoadedFile(path, name, details, over_checkerboard(image))
end

# --- State ---------------------------------------------------------------------------------------

const sample_dir = mktempdir()
const files = Ref(LoadedFile[load(p) for p in vcat(write_samples(sample_dir), abspath.(ARGS))])
const selected = Ref(1)
const button_states = Dict{Int,InteractionState}()
const list_scroll = Ref(VerticalScrollState())

function add_files!(paths::Vector{String})
    for path in paths
        isfile(path) || continue
        push!(files[], load(path))
    end
    selected[] = length(files[])
end

# --- Styles --------------------------------------------------------------------------------------

const BACKGROUND = Vec4f(0.08, 0.08, 0.10, 1.0)
const SURFACE = Vec4f(0.13, 0.13, 0.16, 1.0)
const BORDER = Vec4f(0.26, 0.26, 0.30, 1.0)
const ACCENT = Vec4f(0.25, 0.55, 0.90, 1.0)
const TEXT = Vec4f(0.90, 0.90, 0.92, 1.0)
const MUTED = Vec4f(0.58, 0.58, 0.63, 1.0)

const title_style = TextStyle(color=TEXT, size_points=18)
const item_text_style = TextStyle(color=TEXT, size_points=13)
const detail_style = TextStyle(color=TEXT, size_points=13)
const hint_style = TextStyle(color=MUTED, size_points=12)

const panel_style = ContainerStyle(background_color=SURFACE, border_color=BORDER, border_width=1.0f0,
    corner_radius=8.0f0, padding=10.0f0)
const item_style = ContainerStyle(background_color=Vec4f(0, 0, 0, 0), border_color=Vec4f(0, 0, 0, 0),
    corner_radius=5.0f0, padding=6.0f0)
const item_hover_style = ContainerStyle(background_color=Vec4f(0.20, 0.20, 0.25, 1.0), border_color=Vec4f(0, 0, 0, 0),
    corner_radius=5.0f0, padding=6.0f0)
const item_selected_style = ContainerStyle(background_color=Vec4f(0.14, 0.26, 0.44, 1.0), border_color=ACCENT,
    border_width=1.0f0, corner_radius=5.0f0, padding=6.0f0)

# --- The view ------------------------------------------------------------------------------------

function file_button(i::Int, file::LoadedFile)
    chosen = i == selected[]
    TextButton(file.name;
        on_click=() -> selected[] = i,
        container_style=chosen ? item_selected_style : item_style,
        hover_style=chosen ? item_selected_style : item_hover_style,
        pressed_style=item_selected_style,
        text_style=item_text_style,
        interaction_state=get(button_states, i, InteractionState()),
        on_interaction_state_change=(s) -> button_states[i] = s,
    )
end

function PngReaderDemo()
    list = files[]
    file_list = Container(
        IntrinsicColumn(
            IntrinsicHeight(TextLabel("Files", style=title_style, horizontal_align=:left)),
            IntrinsicHeight(TextLabel("Drop PNG or JPEG files anywhere on the window", style=hint_style,
                horizontal_align=:left)),
            VerticalScrollArea(
                IntrinsicColumn([IntrinsicHeight(file_button(i, f)) for (i, f) in enumerate(list)]; spacing=2.0);
                scroll_state=list_scroll[],
                on_scroll_change=(s) -> list_scroll[] = s,
            );
            spacing=6.0
        );
        style=panel_style
    )

    file = list[clamp(selected[], 1, length(list))]
    picture = file.display === nothing ?
              AlignMiddle(IntrinsicHeight(TextLabel("No picture", style=hint_style))) :
              Image(file.display)
    details = IntrinsicColumn(
        [IntrinsicHeight(TextLabel(line, style=isempty(line) || startswith(line, "Chunks") ? hint_style : detail_style,
            horizontal_align=:left)) for line in file.details];
        spacing=3.0
    )
    viewer = Container(
        IntrinsicColumn(
            IntrinsicHeight(TextLabel(file.name, style=title_style, horizontal_align=:left)),
            FlexibleHeight(IntrinsicRow(
                Container(picture; style=ContainerStyle(background_color=BACKGROUND, corner_radius=6.0f0, padding=8.0f0)),
                FixedWidth(details, 300.0f0);
                spacing=12.0
            ));
            spacing=8.0
        );
        style=panel_style
    )

    content = DropArea(IntrinsicRow(FixedWidth(file_list, 260.0f0), viewer; spacing=12.0)) do paths
        add_files!(paths)
    end
    return Container(content; style=ContainerStyle(background_color=BACKGROUND, padding=14.0f0))
end

Fugl.run(PngReaderDemo; title="PNG reader", window_width_points=1100, window_height_points=640)
