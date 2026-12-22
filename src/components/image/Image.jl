include("utilities.jl")
include("draw.jl")
include("svg_picture.jl")
include("decode_image.jl")
include("decode_png.jl")
include("texture_cache.jl")

struct ImageView <: AbstractView
    horizontal_align::Symbol  # :left, :center, :right
    vertical_align::Symbol    # :top, :middle, :bottom
    picture::RasterPicture
end

"""
An image file or a picture's pixels, scaled to fit its box keeping its shape. An `.svg` file is
drawn as a drawing (`SvgImageView`), rasterized at the size it is shown rather than stretched from a
bitmap; anything else is decoded once into a `RasterPicture`, so a vector backend embeds its pixels.
"""
function Image(
    image_or_path::Union{String,AbstractMatrix{<:RGBA}};
    horizontal_align=:center,
    vertical_align=:middle
)::Union{ImageView,SvgImageView}
    if image_or_path isa String && lowercase(splitext(image_or_path)[2]) == ".svg"
        return SvgImageView(horizontal_align, vertical_align, svg_picture(image_or_path))
    end
    return ImageView(horizontal_align, vertical_align, image_picture(image_or_path))
end

"""The picture's own size, one pixel a point."""
measure(view::ImageView)::Tuple{Float32,Float32} = picture_size(view.picture)

"""
The box `(x, y, width, height)` a picture of `natural_width` × `natural_height` takes in the space
given: scaled to fit, keeping its shape, and aligned within it.
"""
function fitted_image_box(natural_width::Float32, natural_height::Float32, horizontal_align::Symbol,
    vertical_align::Symbol, x::Float32, y::Float32, width::Float32, height::Float32)
    scale = min(width / natural_width, height / natural_height)
    scaled_width, scaled_height = natural_width * scale, natural_height * scale
    return (x + calculate_horizontal_offset(width, scaled_width, horizontal_align),
        y + calculate_image_vertical_offset(height, scaled_height, vertical_align),
        scaled_width, scaled_height)
end

function apply_layout(view::ImageView, x::Float32, y::Float32, width::Float32, height::Float32)
    natural_width, natural_height = picture_size(view.picture)
    return fitted_image_box(natural_width, natural_height, view.horizontal_align, view.vertical_align,
        x, y, width, height)
end

function interpret_view(view::ImageView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    box_x, box_y, box_width, box_height = apply_layout(view, x, y, width, height)
    (box_width > 0 && box_height > 0) || return nothing
    draw_picture(current_backend(), view.picture, box_x, box_y, box_width, box_height, projection_matrix)
end
