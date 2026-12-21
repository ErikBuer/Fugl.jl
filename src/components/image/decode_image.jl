"""
    decode_image(bytes)::Union{Nothing,Matrix{RGBA{N0f8}}}

A PNG or JPEG file's picture, `(height, width)` with the top row first; `nothing` when `bytes` is
neither, or is damaged. PNG goes through libpng's simplified API, which hands back RGBA whatever
the file holds (palette, grey, 16 bits, interlaced); JPEG through libjpeg-turbo's TurboJPEG.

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

"""libpng's `png_image` (png.h), the simplified API's whole state."""
mutable struct PngImage
    opaque::Ptr{Cvoid}
    version::UInt32
    width::UInt32
    height::UInt32
    format::UInt32
    flags::UInt32
    colormap_entries::UInt32
    warning_or_error::UInt32
    message::NTuple{64,UInt8}
end

const PNG_IMAGE_VERSION = UInt32(1)
const PNG_FORMAT_RGBA = UInt32(3)  # PNG_FORMAT_FLAG_COLOR | PNG_FORMAT_FLAG_ALPHA, 8 bits, sRGB

function decode_png(bytes::Vector{UInt8})::Union{Nothing,Matrix{RGBA{N0f8}}}
    image = PngImage(C_NULL, PNG_IMAGE_VERSION, 0, 0, 0, 0, 0, 0, ntuple(_ -> 0x00, Val(64)))
    GC.@preserve bytes begin
        started = ccall((:png_image_begin_read_from_memory, libpng), Cint,
            (Ref{PngImage}, Ptr{UInt8}, Csize_t), image, bytes, length(bytes))
        started == 0 && return nothing  # libpng has released what it made
        image.format = PNG_FORMAT_RGBA
        width, height = Int(image.width), Int(image.height)
        pixels = Vector{UInt8}(undef, 4 * width * height)
        finished = ccall((:png_image_finish_read, libpng), Cint,
            (Ref{PngImage}, Ptr{Cvoid}, Ptr{UInt8}, Int32, Ptr{Cvoid}),
            image, C_NULL, pixels, Int32(4 * width), C_NULL)
        # Released by the read whether it succeeded or not; freeing again is harmless.
        ccall((:png_image_free, libpng), Cvoid, (Ref{PngImage},), image)
        return finished == 0 ? nothing : rgba_rows_to_matrix(pixels, width, height)
    end
end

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
