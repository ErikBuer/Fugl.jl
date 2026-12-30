"""
Every bitmap `Image` has drawn: a file by its path, a matrix by its hash. A `RasterPicture` holds its
pixels and makes its texture on its first draw under a GL backend, so the same entry draws on screen,
headless and into an SVG or PDF.
"""
const texture_cache = Dict{Union{String,UInt},RasterPicture}()

function clear_texture_cache!()
    # The pictures hold textures of the context that is going.
    empty!(texture_cache)
    # An SVG image's pictures hold textures of their own.
    empty!(SVG_PICTURE_CACHE)
    # A globe's tiles are textures of the same context.
    clear_globe_textures!()
    # So are a 3D plot's vertex arrays.
    clear_plot3_gpu_meshes!()
end

"""Anything an image file decodes to, as the pixels a `RasterPicture` holds."""
raster_pixels(image::Matrix{RGBA{N0f8}})::Matrix{RGBA{N0f8}} = image
raster_pixels(image::AbstractMatrix)::Matrix{RGBA{N0f8}} = Matrix{RGBA{N0f8}}(RGBA{N0f8}.(image))

"""
The picture of the image file at `path`, decoded on first use and kept; a grey placeholder (with a
warning) when it cannot be read.
"""
function image_picture(file_path::String)::RasterPicture
    get!(texture_cache, file_path) do
        pixels = try
            decode_image_file(file_path)
        catch e
            log_warning("Failed to read image at path '" * file_path * "'", e)
            nothing
        end
        if pixels === nothing
            log_warning("No PNG or JPEG picture at '" * file_path * "'; using a placeholder texture instead.")
            pixels = fill(rgba_n0f8(0.5f0, 0.5f0, 0.5f0, 1.0f0), 64, 64)
        end
        RasterPicture(pixels)
    end
end

image_picture(image::AbstractMatrix{<:RGBA})::RasterPicture =
    get!(() -> RasterPicture(raster_pixels(image)), texture_cache, hash(image))
