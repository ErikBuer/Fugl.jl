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
function raster_pixels(image::AbstractMatrix)::Matrix{RGBA{N0f8}}
    if image isa IndirectArrays.IndirectArray
        image = image.values[image.index]
    end
    return Matrix{RGBA{N0f8}}(RGBA{N0f8}.(image))
end

"""
The picture of the image file at `path`, decoded on first use and kept; a grey placeholder (with a
warning) when it cannot be read.
"""
function image_picture(file_path::String)::RasterPicture
    get!(texture_cache, file_path) do
        try
            RasterPicture(raster_pixels(FileIO.load(file_path)))
        catch e
            @warn "Failed to load image at path '$file_path': $e"
            @warn "Using a placeholder texture instead."
            RasterPicture(fill(RGBA{N0f8}(0.5, 0.5, 0.5, 1.0), 64, 64))
        end
    end
end

image_picture(image::AbstractMatrix{<:RGBA})::RasterPicture =
    get!(() -> RasterPicture(raster_pixels(image)), texture_cache, hash(image))
