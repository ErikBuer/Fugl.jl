"""
    decode_image(bytes)::Union{Nothing,Matrix{RGBA{N0f8}}}

A PNG or JPEG file's picture, `(height, width)` with the top row first; `nothing` when `bytes` is
neither, or is damaged. PNG is read in Julia, on the zlib Julia ships (`decode_png`: palette, grey,
16 bits, interlaced); JPEG through libjpeg-turbo's TurboJPEG.

Fugl decodes these itself rather than through FileIO, which loads a decoder package when it is
first asked: `juliac --trim` cannot compile that, so a trimmed program could show no image. Other
formats are for the application to decode; `Image` takes a matrix of colours too.
"""
function decode_image(bytes::Vector{UInt8})::Union{Nothing,Matrix{RGBA{N0f8}}}
    is_png(bytes) && return decode_png(bytes)
    is_jpeg(bytes) && return decode_jpeg(bytes)
    return nothing
end

"""The picture in the image file at `path`, or `nothing` (see [`decode_image`](@ref))."""
decode_image_file(path::AbstractString)::Union{Nothing,Matrix{RGBA{N0f8}}} = decode_image(read(path))

const PNG_SIGNATURE = UInt8[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]

is_png(bytes::Vector{UInt8}) = length(bytes) >= 8 && view(bytes, 1:8) == PNG_SIGNATURE
is_jpeg(bytes::Vector{UInt8}) = length(bytes) >= 3 && bytes[1] == 0xff && bytes[2] == 0xd8 && bytes[3] == 0xff

const TJPF_RGBA = Cint(7)

function decode_jpeg(bytes::Vector{UInt8})::Union{Nothing,Matrix{RGBA{N0f8}}}
    handle = ccall((:tjInitDecompress, libturbojpeg), Ptr{Cvoid}, ())
    handle == C_NULL && return nothing
    try
        width, height = Ref{Cint}(0), Ref{Cint}(0)
        subsampling, colorspace = Ref{Cint}(0), Ref{Cint}(0)
        GC.@preserve bytes begin
            header = ccall((:tjDecompressHeader3, libturbojpeg), Cint,
                (Ptr{Cvoid}, Ptr{UInt8}, Culong, Ref{Cint}, Ref{Cint}, Ref{Cint}, Ref{Cint}),
                handle, bytes, length(bytes), width, height, subsampling, colorspace)
            header == 0 || return nothing
            w, h = Int(width[]), Int(height[])
            pixels = Vector{UInt8}(undef, 4 * w * h)
            status = ccall((:tjDecompress2, libturbojpeg), Cint,
                (Ptr{Cvoid}, Ptr{UInt8}, Culong, Ptr{UInt8}, Cint, Cint, Cint, Cint, Cint),
                handle, bytes, length(bytes), pixels, w, 4 * w, h, TJPF_RGBA, 0)
            status == 0 || return nothing
            return rgba_rows_to_matrix(pixels, w, h)
        end
    finally
        ccall((:tjDestroy, libturbojpeg), Cint, (Ptr{Cvoid},), handle)
    end
end

"""RGBA bytes, row after row from the top, as a `(height, width)` matrix."""
function rgba_rows_to_matrix(pixels::Vector{UInt8}, width::Int, height::Int)::Matrix{RGBA{N0f8}}
    image = Matrix{RGBA{N0f8}}(undef, height, width)
    for row in 1:height, column in 1:width
        k = 4 * ((row - 1) * width + (column - 1))
        image[row, column] = RGBA{N0f8}(reinterpret(N0f8, pixels[k+1]), reinterpret(N0f8, pixels[k+2]),
            reinterpret(N0f8, pixels[k+3]), reinterpret(N0f8, pixels[k+4]))
    end
    return image
end
