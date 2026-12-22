"""
    decode_png(bytes)::Union{Nothing,Matrix{RGBA{N0f8}}}

A PNG file's picture as RGBA, `(height, width)` with the top row first; `nothing` when the file is
damaged or not one Fugl reads. Every kind the PNG specification defines is read: grey, grey with
alpha, RGB, RGBA and palette, at every bit depth (1, 2, 4, 8, 16), with `tRNS` transparency and
Adam7 interlacing. Sixteen-bit samples are rounded to eight. `gAMA`, `cHRM`, `iCCP` and `sRGB`
are ignored: the samples are taken as sRGB, which is what nearly every file holds.

Chunks are walked here and the image data inflated by zlib (`uncompress`, into the size the header
implies), so the only library it takes is the zlib Julia ships, which `encode_png` writes with.
A critical chunk with a bad CRC fails the file; an ancillary one is skipped, as libpng does.
"""
function decode_png(bytes::Vector{UInt8})::Union{Nothing,Matrix{RGBA{N0f8}}}
    is_png(bytes) || return nothing
    header = nothing
    palette = UInt8[]          # r, g, b per entry
    transparency = UInt8[]     # the tRNS chunk's data, read once the colour type is known
    compressed = UInt8[]
    position = 9
    while position + 11 <= length(bytes)
        declared_length = png_read_u32(bytes, position)
        declared_length <= length(bytes) || return nothing   # before `Int`, which a 32-bit one may not hold
        chunk_length = Int(declared_length)
        type_start = position + 4
        data_start = position + 8
        data_end = data_start + chunk_length - 1
        data_end + 4 <= length(bytes) || return nothing
        critical = (bytes[type_start] & 0x20) == 0x00   # an upper-case first letter
        if png_chunk_crc(bytes, type_start, chunk_length + 4) != png_read_u32(bytes, data_end + 1)
            critical && return nothing
            position = data_end + 5
            continue
        end
        chunk_type = png_chunk_type(bytes, type_start)
        if chunk_type == PNG_IHDR
            chunk_length == 13 || return nothing
            header = png_read_header(bytes, data_start)
            header === nothing && return nothing
        elseif header === nothing
            return nothing   # IHDR must come first
        elseif chunk_type == PNG_PLTE
            (chunk_length % 3 == 0 && chunk_length <= 3 * 256) || return nothing
            palette = bytes[data_start:data_end]
        elseif chunk_type == PNG_TRNS
            transparency = bytes[data_start:data_end]
        elseif chunk_type == PNG_IDAT
            append!(compressed, view(bytes, data_start:data_end))
        elseif chunk_type == PNG_IEND
            break
        elseif critical
            return nothing   # a critical chunk this decoder does not know
        end
        position = data_end + 5
    end
    header === nothing && return nothing
    isempty(compressed) && return nothing
    header.color_type == 0x03 && isempty(palette) && return nothing

    # Deflate expands at most 1032 to 1: a header asking for more than its data can hold is a lie,
    # and is not given the memory.
    expected = png_data_size(header)
    expected <= 1032 * Int64(length(compressed)) + 1024 || return nothing
    raw = png_inflate(compressed, Int(expected))
    raw === nothing && return nothing
    return png_pixels(raw, header, palette, transparency)
end

const PNG_IHDR = 0x49484452
const PNG_PLTE = 0x504c5445
const PNG_TRNS = 0x74524e53
const PNG_IDAT = 0x49444154
const PNG_IEND = 0x49454e44

"""The largest width or height read, libpng's default limit: a header is not trusted with memory."""
const PNG_MAX_DIMENSION = 1_000_000

struct PngHeader
    width::Int
    height::Int
    bit_depth::Int
    color_type::UInt8
    interlaced::Bool
    channels::Int
end

png_read_u32(bytes::Vector{UInt8}, i::Int)::UInt32 =
    (UInt32(bytes[i]) << 24) | (UInt32(bytes[i+1]) << 16) | (UInt32(bytes[i+2]) << 8) | UInt32(bytes[i+3])

png_chunk_type(bytes::Vector{UInt8}, i::Int)::UInt32 = png_read_u32(bytes, i)

"""The CRC of `count` bytes from `start`: a chunk's type and data."""
function png_chunk_crc(bytes::Vector{UInt8}, start::Int, count::Int)::UInt32
    crc = GC.@preserve bytes ccall((:crc32, libz), Culong, (Culong, Ptr{UInt8}, Cuint),
        0, pointer(bytes, start), count)
    return UInt32(crc)
end

"""
IHDR, or `nothing` for a size, depth, colour type or method the specification does not allow.
"""
function png_read_header(bytes::Vector{UInt8}, i::Int)::Union{Nothing,PngHeader}
    declared_width, declared_height = png_read_u32(bytes, i), png_read_u32(bytes, i + 4)
    (1 <= declared_width <= PNG_MAX_DIMENSION && 1 <= declared_height <= PNG_MAX_DIMENSION) || return nothing
    width, height = Int(declared_width), Int(declared_height)
    bit_depth = Int(bytes[i+8])
    color_type = bytes[i+9]
    compression, filter, interlace = bytes[i+10], bytes[i+11], bytes[i+12]
    (compression == 0x00 && filter == 0x00 && interlace <= 0x01) || return nothing
    allowed = color_type == 0x00 ? bit_depth in (1, 2, 4, 8, 16) :
              color_type == 0x03 ? bit_depth in (1, 2, 4, 8) :
              color_type in (0x02, 0x04, 0x06) ? bit_depth in (8, 16) : false
    allowed || return nothing
    channels = color_type == 0x00 ? 1 : color_type == 0x02 ? 3 : color_type == 0x03 ? 1 :
                                                                 color_type == 0x04 ? 2 : 4
    return PngHeader(width, height, bit_depth, color_type, interlace == 0x01, channels)
end

"""
Bytes in one filtered row of `width` pixels, its filter-type byte not counted.
"""
png_row_bytes(header::PngHeader, width::Int)::Int = cld(width * header.channels * header.bit_depth, 8)

"""
Adam7's seven passes: first row, first column, row step, column step — each pass a smaller image
of every `step`th pixel from its start.
"""
const ADAM7_PASSES = ((0, 0, 8, 8), (0, 4, 8, 8), (4, 0, 8, 4), (0, 2, 4, 4), (2, 0, 4, 2), (0, 1, 2, 2), (1, 0, 2, 1))

"""
How many pixels a pass takes from `size` pixels, starting at `start` with `step`.
"""
adam7_count(size::Int, start::Int, step::Int)::Int = size > start ? cld(size - start, step) : 0

"""
The size of the inflated image data: each pass's rows, each with its filter byte. In `Int64`, which
a 32-bit `Int` may not hold for a large header.
"""
function png_data_size(header::PngHeader)::Int64
    header.interlaced || return Int64(header.height) * (1 + png_row_bytes(header, header.width))
    total = Int64(0)
    for (row0, column0, row_step, column_step) in ADAM7_PASSES
        width = adam7_count(header.width, column0, column_step)
        height = adam7_count(header.height, row0, row_step)
        (width == 0 || height == 0) && continue
        total += Int64(height) * (1 + png_row_bytes(header, width))
    end
    return total
end

"""The zlib stream `compressed`, inflated; `nothing` unless it holds exactly `expected` bytes."""
function png_inflate(compressed::Vector{UInt8}, expected::Int)::Union{Nothing,Vector{UInt8}}
    output = Vector{UInt8}(undef, expected)
    output_length = Ref{Culong}(expected)
    status = GC.@preserve compressed output ccall((:uncompress, libz), Cint,
        (Ptr{UInt8}, Ptr{Culong}, Ptr{UInt8}, Culong),
        output, output_length, compressed, length(compressed))
    (status == 0 && output_length[] == expected) || return nothing
    return output
end

"""
Undo each row's filter in place: `raw[start]` is a row's filter byte, its `row_bytes` bytes follow,
`step` is the bytes in one pixel (at least one). Returns false on an unknown filter type.
"""
function png_unfilter!(raw::Vector{UInt8}, start::Int, rows::Int, row_bytes::Int, step::Int)::Bool
    for row in 0:(rows-1)
        line = start + row * (row_bytes + 1)          # the filter byte
        above = line - (row_bytes + 1)                # the row above's filter byte
        filter = raw[line]
        filter <= 0x04 || return false
        # One loop per filter: a branch per byte costs a third of the decode. A missing row above
        # (the first) reads as zeros, so there "up" is nothing and Paeth is "left".
        first = row == 0
        if filter == 0x01 || (first && filter == 0x04)
            @inbounds for i in (step+1):row_bytes
                raw[line+i] += raw[line+i-step]
            end
        elseif filter == 0x02
            first && continue
            @inbounds for i in 1:row_bytes
                raw[line+i] += raw[above+i]
            end
        elseif filter == 0x03
            @inbounds for i in 1:row_bytes
                left = i > step ? raw[line+i-step] : 0x00
                up = first ? 0x00 : raw[above+i]
                raw[line+i] += UInt8((UInt16(left) + UInt16(up)) >> 1)
            end
        elseif filter == 0x04
            @inbounds for i in 1:step
                raw[line+i] += raw[above+i]   # left and up-left are zero: Paeth picks up
            end
            @inbounds for i in (step+1):row_bytes
                raw[line+i] += png_paeth(raw[line+i-step], raw[above+i], raw[above+i-step])
            end
        end
    end
    return true
end

"""Unfilter the data and spread its pixels, pass by pass when it is interlaced, into an RGBA matrix."""
function png_pixels(raw::Vector{UInt8}, header::PngHeader, palette::Vector{UInt8},
    transparency::Vector{UInt8})::Union{Nothing,Matrix{RGBA{N0f8}}}
    image = Matrix{RGBA{N0f8}}(undef, header.height, header.width)
    step = max(1, (header.channels * header.bit_depth) ÷ 8)
    if !header.interlaced
        row_bytes = png_row_bytes(header, header.width)
        png_unfilter!(raw, 1, header.height, row_bytes, step) || return nothing
        png_place_pass!(image, raw, 1, header, palette, transparency,
            header.width, header.height, 0, 0, 1, 1)
        return image
    end
    start = 1
    for (row0, column0, row_step, column_step) in ADAM7_PASSES
        width = adam7_count(header.width, column0, column_step)
        height = adam7_count(header.height, row0, row_step)
        (width == 0 || height == 0) && continue
        row_bytes = png_row_bytes(header, width)
        png_unfilter!(raw, start, height, row_bytes, step) || return nothing
        png_place_pass!(image, raw, start, header, palette, transparency,
            width, height, row0, column0, row_step, column_step)
        start += height * (row_bytes + 1)
    end
    return image
end

"""
The unfiltered rows of one pass (or the whole image), from `raw[start]`, placed in `image`: pixel
(r, c) of the pass is the image's (row0 + r·row_step, column0 + c·column_step), from zero.
"""
function png_place_pass!(image::Matrix{RGBA{N0f8}}, raw::Vector{UInt8}, start::Int, header::PngHeader,
    palette::Vector{UInt8}, transparency::Vector{UInt8}, width::Int, height::Int,
    row0::Int, column0::Int, row_step::Int, column_step::Int)
    row_bytes = png_row_bytes(header, width)
    depth = header.bit_depth
    color_type = header.color_type
    channels = header.channels
    # tRNS for grey and RGB: the one sample value (raw, at the file's depth) that is transparent.
    key_gray = (color_type == 0x00 && length(transparency) >= 2) ? Int(png_read_u16(transparency, 1)) : -1
    has_key_rgb = color_type == 0x02 && length(transparency) >= 6
    key_r = has_key_rgb ? Int(png_read_u16(transparency, 1)) : -1
    key_g = has_key_rgb ? Int(png_read_u16(transparency, 3)) : -1
    key_b = has_key_rgb ? Int(png_read_u16(transparency, 5)) : -1
    palette_entries = length(palette) ÷ 3
    gray_scale = depth < 8 ? 255 ÷ ((1 << depth) - 1) : 1
    for r in 0:(height-1)
        line = start + r * (row_bytes + 1) + 1         # the row's first data byte
        image_row = row0 + r * row_step + 1
        for c in 0:(width-1)
            image_column = column0 + c * column_step + 1
            pixel = if depth < 8
                bit = c * depth
                byte = raw[line+(bit>>3)]
                value = Int((byte >> (8 - depth - (bit & 7))) & UInt8((1 << depth) - 1))
                if color_type == 0x03
                    png_palette_pixel(palette, palette_entries, transparency, value)
                else
                    v = UInt8(value * gray_scale)
                    png_rgba(v, v, v, value == key_gray ? 0x00 : 0xff)
                end
            elseif depth == 8
                k = line + c * channels
                if color_type == 0x00
                    v = raw[k]
                    png_rgba(v, v, v, Int(v) == key_gray ? 0x00 : 0xff)
                elseif color_type == 0x02
                    red, green, blue = raw[k], raw[k+1], raw[k+2]
                    keyed = Int(red) == key_r && Int(green) == key_g && Int(blue) == key_b
                    png_rgba(red, green, blue, keyed ? 0x00 : 0xff)
                elseif color_type == 0x03
                    png_palette_pixel(palette, palette_entries, transparency, Int(raw[k]))
                elseif color_type == 0x04
                    png_rgba(raw[k], raw[k], raw[k], raw[k+1])
                else
                    png_rgba(raw[k], raw[k+1], raw[k+2], raw[k+3])
                end
            else   # 16 bits a sample, big-endian
                k = line + 2 * c * channels
                if color_type == 0x00
                    s = png_read_u16(raw, k)
                    v = png_to_8bit(s)
                    png_rgba(v, v, v, Int(s) == key_gray ? 0x00 : 0xff)
                elseif color_type == 0x02
                    sr, sg, sb = png_read_u16(raw, k), png_read_u16(raw, k + 2), png_read_u16(raw, k + 4)
                    keyed = Int(sr) == key_r && Int(sg) == key_g && Int(sb) == key_b
                    png_rgba(png_to_8bit(sr), png_to_8bit(sg), png_to_8bit(sb), keyed ? 0x00 : 0xff)
                elseif color_type == 0x04
                    v = png_to_8bit(png_read_u16(raw, k))
                    png_rgba(v, v, v, png_to_8bit(png_read_u16(raw, k + 2)))
                else
                    png_rgba(png_to_8bit(png_read_u16(raw, k)), png_to_8bit(png_read_u16(raw, k + 2)),
                        png_to_8bit(png_read_u16(raw, k + 4)), png_to_8bit(png_read_u16(raw, k + 6)))
                end
            end
            image[image_row, image_column] = pixel
        end
    end
    return nothing
end

png_read_u16(bytes::Vector{UInt8}, i::Int)::UInt16 = (UInt16(bytes[i]) << 8) | UInt16(bytes[i+1])

"""
A 16-bit sample rounded to 8 bits.
"""
png_to_8bit(s::UInt16)::UInt8 = UInt8((UInt32(s) * 255 + 32767) ÷ 65535)

"""
Palette entry `index` with its tRNS alpha (opaque past the end of tRNS; black past the palette's).
"""
function png_palette_pixel(palette::Vector{UInt8}, entries::Int, transparency::Vector{UInt8},
    index::Int)::RGBA{N0f8}
    index < entries || return png_rgba(0x00, 0x00, 0x00, 0xff)
    a = index < length(transparency) ? transparency[index+1] : 0xff
    return png_rgba(palette[3index+1], palette[3index+2], palette[3index+3], a)
end

"""
An `RGBA{N0f8}` from four bytes.
"""
png_rgba(red::UInt8, green::UInt8, blue::UInt8, alpha::UInt8)::RGBA{N0f8} =
    RGBA{N0f8}(reinterpret(N0f8, red), reinterpret(N0f8, green), reinterpret(N0f8, blue), reinterpret(N0f8, alpha))
