using Test, Fugl
using Fugl: RGBA, N0f8
using Random: MersenneTwister

const PNG_CHANNELS = Dict(0x00 => 1, 0x02 => 3, 0x03 => 1, 0x04 => 2, 0x06 => 4)
const PNG_ADAM7 = ((0, 0, 8, 8), (0, 4, 8, 8), (4, 0, 8, 4), (0, 2, 4, 4), (2, 0, 4, 2), (0, 1, 2, 2), (1, 0, 2, 1))

crc(data::Vector{UInt8}) = UInt32(ccall((:crc32, Fugl.libz), Culong, (Culong, Ptr{UInt8}, Cuint), 0, data, length(data)))

function test_chunk!(io::IOBuffer, type::String, data::Vector{UInt8})
    typed = vcat(Vector{UInt8}(codeunits(type)), data)
    write(io, hton(UInt32(length(data))), typed, hton(crc(typed)))
end

"""Samples (one vector per pixel, at the file's depth) packed into a row's bytes."""
function pack_row(pixels, depth::Int)::Vector{UInt8}
    out = UInt8[]
    if depth == 8
        for p in pixels, s in p; push!(out, UInt8(s)); end
    elseif depth == 16
        for p in pixels, s in p; push!(out, UInt8(s >> 8), UInt8(s & 0xff)); end
    else
        bits, n = 0, 0
        for p in pixels, s in p
            bits = (bits << depth) | s
            n += depth
            n == 8 && (push!(out, UInt8(bits)); bits=n = 0)
        end
        n > 0 && push!(out, UInt8(bits << (8 - n)))
    end
    return out
end

"""Rows filtered with a random filter each, as a PNG encoder would choose them."""
function filter_rows(rows::Vector{Vector{UInt8}}, step::Int, rng)::Vector{UInt8}
    out = UInt8[]
    previous = zeros(UInt8, length(rows[1]))
    filtered = similar(previous)
    for row in rows
        filter = UInt8(rand(rng, 0:4))
        test_filter_row!(filtered, row, previous, filter, step)
        push!(out, filter)
        append!(out, filtered)
        previous = row
    end
    return out
end

# encode_png's filter assumes four bytes a pixel; the test's own takes any.
function test_filter_row!(out, row, above, filter, step)
    for i in eachindex(row)
        left = i > step ? row[i-step] : 0x00
        up = above[i]
        up_left = i > step ? above[i-step] : 0x00
        predicted = filter == 0x00 ? 0x00 : filter == 0x01 ? left : filter == 0x02 ? up :
                                                                    filter == 0x03 ? UInt8((Int(left) + Int(up)) >> 1) : Fugl.png_paeth(left, up, up_left)
        out[i] = row[i] - predicted
    end
end

function write_test_png(samples::Matrix{Vector{Int}}, depth::Int, color_type::UInt8, interlaced::Bool, rng;
    palette::Vector{UInt8}=UInt8[], trns::Vector{UInt8}=UInt8[], idat_pieces::Int=3)::Vector{UInt8}
    h, w = size(samples)
    step = max(1, PNG_CHANNELS[color_type] * depth ÷ 8)
    data = UInt8[]
    if interlaced
        for (r0, c0, rs, cs) in PNG_ADAM7
            rows = [pack_row([samples[r+1, c+1] for c in c0:cs:(w-1)], depth) for r in r0:rs:(h-1)]
            rows = filter(!isempty, rows)
            isempty(rows) || append!(data, filter_rows(rows, step, rng))
        end
    else
        append!(data, filter_rows([pack_row([samples[r, c] for c in 1:w], depth) for r in 1:h], step, rng))
    end
    compressed = Fugl.flate_compress(data)
    io = IOBuffer()
    write(io, Fugl.PNG_SIGNATURE)
    test_chunk!(io, "IHDR", vcat(reinterpret(UInt8, [hton(UInt32(w)), hton(UInt32(h))]),
        UInt8[depth, color_type, 0, 0, interlaced]))
    isempty(palette) || test_chunk!(io, "PLTE", palette)
    isempty(trns) || test_chunk!(io, "tRNS", trns)
    test_chunk!(io, "tEXt", Vector{UInt8}(codeunits("Comment\0ancillary, skipped")))
    piece = cld(length(compressed), idat_pieces)
    for k in 1:piece:length(compressed)
        test_chunk!(io, "IDAT", compressed[k:min(end, k+piece-1)])
    end
    test_chunk!(io, "IEND", UInt8[])
    return take!(io)
end

to8(s::Int, depth::Int) = depth == 16 ? (s * 255 + 32767) ÷ 65535 : depth == 8 ? s : s * (255 ÷ (2^depth - 1))
bytes(p::RGBA{N0f8}) = Int.(reinterpret.(UInt8, (p.r, p.g, p.b, p.alpha)))

"""What a pixel of these samples should decode to."""
function expected_pixel(s::Vector{Int}, depth::Int, color_type::UInt8, palette, trns, key)
    color_type == 0x03 && return (Int(palette[3s[1]+1]), Int(palette[3s[1]+2]), Int(palette[3s[1]+3]),
        s[1] < length(trns) ? Int(trns[s[1]+1]) : 255)
    keyed = key !== nothing && s == key
    color_type == 0x00 && (v=to8(s[1], depth); return (v, v, v, keyed ? 0 : 255))
    color_type == 0x02 && return (to8(s[1], depth), to8(s[2], depth), to8(s[3], depth), keyed ? 0 : 255)
    color_type == 0x04 && (v=to8(s[1], depth); return (v, v, v, to8(s[2], depth)))
    return (to8(s[1], depth), to8(s[2], depth), to8(s[3], depth), to8(s[4], depth))
end

@testset "PNG decoding" begin
    rng = MersenneTwister(1)
    kinds = [(0x00, (1, 2, 4, 8, 16)), (0x02, (8, 16)), (0x03, (1, 2, 4, 8)), (0x04, (8, 16)), (0x06, (8, 16))]

    @testset "type $color_type, $depth bits, $(interlaced ? "interlaced" : "progressive"), $(w)×$(h)$(with_trns ? ", tRNS" : "")" for (color_type, depths) in kinds, depth in depths, interlaced in (false, true),
        (w, h) in ((37, 23), (1, 1), (3, 9), (9, 2)), with_trns in (false, true)

        with_trns && color_type in (0x04, 0x06) && continue
        channels = PNG_CHANNELS[color_type]
        samples = [rand(rng, 0:(2^depth-1), channels) for _ in 1:h, _ in 1:w]
        palette = color_type == 0x03 ? rand(rng, UInt8, 3 * 2^depth) : UInt8[]
        trns, key = UInt8[], nothing
        if with_trns && color_type == 0x03
            trns = rand(rng, UInt8, max(1, 2^depth ÷ 2))   # shorter than the palette: the rest opaque
        elseif with_trns
            key = samples[1, 1]                             # this value is transparent
            trns = reduce(vcat, [UInt8[s>>8, s&0xff] for s in key])
        end
        file = write_test_png(samples, depth, color_type, interlaced, rng; palette, trns)
        image = Fugl.decode_image(file)
        @test image isa Matrix{RGBA{N0f8}}
        @test size(image) == (h, w)
        @test all(Tuple(bytes(image[r, c])) == expected_pixel(samples[r, c], depth, color_type, palette, trns, key)
                  for r in 1:h, c in 1:w)
    end

    @testset "encode_png round trip" begin
        for (h, w) in ((1, 1), (17, 31), (64, 3))
            picture = [RGBA{N0f8}(reinterpret(N0f8, rand(rng, UInt8)), reinterpret(N0f8, rand(rng, UInt8)),
                reinterpret(N0f8, rand(rng, UInt8)), reinterpret(N0f8, rand(rng, UInt8))) for _ in 1:h, _ in 1:w]
            @test Fugl.decode_image(Fugl.encode_png(picture)) == picture
        end
    end

    @testset "damaged files give nothing" begin
        samples = [rand(rng, 0:255, 4) for _ in 1:20, _ in 1:20]
        good = write_test_png(samples, 8, 0x06, false, rng)
        @test Fugl.decode_image(good) isa Matrix
        for n in (8, 9, 20, 33, 40, length(good) ÷ 2)
            @test Fugl.decode_image(good[1:n]) === nothing        # truncated
        end
        # Truncated after the data, IEND missing: the picture is all there.
        @test Fugl.decode_image(good[1:(end-12)]) isa Matrix
        broken_crc = copy(good)
        broken_crc[30] ⊻= 0x01           # a CRC byte of IHDR
        @test Fugl.decode_image(broken_crc) === nothing
        # Random damage, with each chunk's CRC made right again so the decoder reads past it.
        threw = false
        for trial in 1:500
            file = copy(good)
            for _ in 1:rand(rng, 1:4)
                file[rand(rng, 9:length(file))] = rand(rng, UInt8)
            end
            position = 9
            while position + 11 <= length(file)
                len = Int(ntoh(reinterpret(UInt32, file[position:(position+3)])[1]))
                position + 11 + len <= length(file) || break
                c = crc(file[(position+4):(position+7+len)])
                file[(position+8+len):(position+11+len)] = reinterpret(UInt8, [hton(c)])
                position += 12 + len
            end
            try
                result = Fugl.decode_image(file)
                result === nothing || result isa Matrix{RGBA{N0f8}} || (threw = true)
            catch
                threw = true
            end
        end
        @test !threw
        # A header claiming far more than its data can inflate to.
        huge = copy(good)
        huge[17:24] = reinterpret(UInt8, [hton(UInt32(1_000_000)), hton(UInt32(1_000_000))])
        huge[30:33] = reinterpret(UInt8, [hton(crc(huge[13:29]))])
        @test Fugl.decode_image(huge) === nothing
        # A chunk length past the end of the file.
        long = copy(good)
        long[9:12] .= 0xff
        @test Fugl.decode_image(long) === nothing
    end
end
