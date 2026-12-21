"""
    encode_png(image)::Union{Vector{UInt8},Nothing}

An RGBA image as a PNG file, its first row on top; `nothing` when zlib refuses.

Written here rather than through FileIO, which finds its PNG writer by loading a package when it is
first asked: `juliac --trim` cannot compile that, so a trimmed program could not export a raster.
Each row is filtered the way that leaves its bytes smallest (the PNG specification's heuristic,
section 12.8), then the whole is deflated by zlib.
"""
function encode_png(image::Matrix{RGBA{N0f8}})::Union{Vector{UInt8},Nothing}
    height, width = size(image)
    stride = 4 * width
    previous = zeros(UInt8, stride)
    current = Vector{UInt8}(undef, stride)
    candidate = Vector{UInt8}(undef, stride)
    best = Vector{UInt8}(undef, stride)
    filtered = Vector{UInt8}(undef, height * (stride + 1))
    for row in 1:height
        for column in 1:width
            pixel = image[row, column]
            k = 4 * (column - 1)
            current[k+1] = reinterpret(UInt8, red(pixel))
            current[k+2] = reinterpret(UInt8, green(pixel))
            current[k+3] = reinterpret(UInt8, blue(pixel))
            current[k+4] = reinterpret(UInt8, alpha(pixel))
        end
        best_filter, best_cost = 0x00, typemax(Int)
        for filter in 0x00:0x04
            cost = png_filter_row!(candidate, current, previous, filter)
            if cost < best_cost
                best_filter, best_cost = filter, cost
                copyto!(best, candidate)
            end
        end
        start = (row - 1) * (stride + 1)
        filtered[start+1] = best_filter
        copyto!(filtered, start + 2, best, 1, stride)
        current, previous = previous, current
    end
    compressed = flate_compress(filtered)
    compressed === nothing && return nothing

    io = IOBuffer()
    write(io, UInt8[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
    header = IOBuffer()
    write(header, hton(UInt32(width)), hton(UInt32(height)))
    write(header, UInt8[8, 6, 0, 0, 0])  # 8 bits a channel, RGBA, deflate, adaptive filtering, no interlace
    png_chunk(io, "IHDR", take!(header))
    png_chunk(io, "IDAT", compressed)
    png_chunk(io, "IEND", UInt8[])
    return take!(io)
end

"""
Filter one row of RGBA bytes (`filter` 0–4: none, sub, up, average, Paeth) into `out`, and return
the sum of the filtered bytes read as signed — the smaller, the better it usually compresses.
"""
function png_filter_row!(out::Vector{UInt8}, row::Vector{UInt8}, above::Vector{UInt8}, filter::UInt8)::Int
    cost = 0
    for i in eachindex(row)
        left = i > 4 ? row[i-4] : 0x00
        up = above[i]
        up_left = i > 4 ? above[i-4] : 0x00
        predicted = filter == 0x00 ? 0x00 :
                    filter == 0x01 ? left :
                    filter == 0x02 ? up :
                    filter == 0x03 ? UInt8((Int(left) + Int(up)) >> 1) :
                    png_paeth(left, up, up_left)
        value = row[i] - predicted
        out[i] = value
        cost += abs(Int(reinterpret(Int8, value)))
    end
    return cost
end

"""The Paeth predictor: whichever of left, above and above-left is closest to `left + up - up_left`."""
function png_paeth(left::UInt8, up::UInt8, up_left::UInt8)::UInt8
    estimate = Int(left) + Int(up) - Int(up_left)
    to_left, to_up, to_up_left = abs(estimate - left), abs(estimate - up), abs(estimate - up_left)
    to_left <= to_up && to_left <= to_up_left && return left
    to_up <= to_up_left && return up
    return up_left
end

"""Write one PNG chunk: its length, type, data and the CRC of type and data."""
function png_chunk(io::IO, type::String, data::Vector{UInt8})
    type_bytes = Vector{UInt8}(codeunits(type))
    write(io, hton(UInt32(length(data))))
    write(io, type_bytes)
    write(io, data)
    crc = ccall((:crc32, libz), Culong, (Culong, Ptr{UInt8}, Cuint), 0, type_bytes, length(type_bytes))
    crc = ccall((:crc32, libz), Culong, (Culong, Ptr{UInt8}, Cuint), crc, data, length(data))
    write(io, hton(UInt32(crc)))
    return nothing
end

const BASE64_ALPHABET = Vector{UInt8}(codeunits("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"))

"""
    base64_text(data)::String

`data` in base64 (RFC 4648, padded), for a `data:` URI. Base64.jl's `base64encode` writes through a
stream typed only as `IO`, which `juliac --trim` cannot compile.
"""
function base64_text(data::Vector{UInt8})::String
    out = Vector{UInt8}(undef, 4 * cld(length(data), 3))
    k = 0
    for i in 1:3:length(data)
        remaining = length(data) - i + 1
        b1 = UInt32(data[i])
        b2 = remaining > 1 ? UInt32(data[i+1]) : UInt32(0)
        b3 = remaining > 2 ? UInt32(data[i+2]) : UInt32(0)
        group = (b1 << 16) | (b2 << 8) | b3
        out[k+1] = BASE64_ALPHABET[(group>>18)&0x3f+1]
        out[k+2] = BASE64_ALPHABET[(group>>12)&0x3f+1]
        out[k+3] = remaining > 1 ? BASE64_ALPHABET[(group>>6)&0x3f+1] : UInt8('=')
        out[k+4] = remaining > 2 ? BASE64_ALPHABET[group&0x3f+1] : UInt8('=')
        k += 4
    end
    return String(out)
end
