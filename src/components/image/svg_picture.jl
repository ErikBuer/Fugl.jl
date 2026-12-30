"""
An SVG document read to be drawn here: its text in the font text views draw in, or left out without
FreeType (`freetype_active`), when text views draw stubs.
"""
read_svg_drawing(text::AbstractString)::SVG.SvgDrawing =
    SVG.read_svg(text; font=freetype_active() ? DEFAULT_FONT_PATH[] : nothing)

"""
A drawing and the pictures made of it, by pixel size. A few sizes are kept, since one icon is
often drawn at two sizes in a frame; past that they are made again.
"""
mutable struct SvgPicture <: AbstractPicture
    drawing::SVG.SvgDrawing
    rasters::Dict{Tuple{Int,Int},RasterPicture}
end

SvgPicture(drawing::SVG.SvgDrawing) = SvgPicture(drawing, Dict{Tuple{Int,Int},RasterPicture}())

const SVG_PICTURE_SIZES_KEPT = 4

"""`(width, height)` in points: the document's own size, one CSS pixel a point."""
picture_size(picture::SvgPicture)::Tuple{Float32,Float32} = (picture.drawing.width, picture.drawing.height)

"""
The picture rasterized at `columns` × `rows` pixels — or, past `SVG.SVG_MAX_RASTER_PIXELS`, at the
largest size of the same shape within it.
"""
function svg_raster(picture::SvgPicture, columns::Int, rows::Int)::RasterPicture
    shrink = sqrt(SVG.SVG_MAX_RASTER_PIXELS / max(1, columns * rows))
    if shrink < 1
        columns, rows = max(1, floor(Int, columns * shrink)), max(1, floor(Int, rows * shrink))
    end
    raster = get(picture.rasters, (columns, rows), nothing)
    raster === nothing || return raster
    length(picture.rasters) >= SVG_PICTURE_SIZES_KEPT && empty!(picture.rasters)
    return picture.rasters[(columns, rows)] = RasterPicture(SVG.rasterize_svg(picture.drawing, columns, rows))
end

"""
Draw the picture over the box, rasterized at the box's size in device pixels. The rasterizing is
done whatever the backend, so a headless pass compiles it; a vector backend embeds the pixels.
"""
function draw_picture(backend::RenderBackend, picture::SvgPicture, x::Float32, y::Float32, width::Float32,
    height::Float32, projection_matrix::Mat4{Float32})
    scale = render_scale()
    raster = svg_raster(picture, max(1, round(Int, width * scale)), max(1, round(Int, height * scale)))
    draw_picture(backend, raster, x, y, width, height, projection_matrix)
end

"""Every SVG file `Image` has drawn, by path."""
const SVG_PICTURE_CACHE = Dict{String,Union{Nothing,SvgPicture}}()

"""
The picture of the SVG file at `path`, read on first use and kept, as `Image` keeps a bitmap's
texture; `nothing` (with a warning, once) when it cannot be read.
"""
function svg_picture(path::String)::Union{Nothing,SvgPicture}
    get!(SVG_PICTURE_CACHE, path) do
        try
            SvgPicture(read_svg_drawing(read(path, String)))
        catch e
            log_warning("Failed to read SVG image at path '" * path * "'", e)
            nothing
        end
    end
end

"""An SVG file as `Image` shows one: scaled to fit its box, keeping its shape, aligned within it."""
struct SvgImageView <: AbstractView
    horizontal_align::Symbol
    vertical_align::Symbol
    picture::Union{Nothing,SvgPicture}
end

measure(view::SvgImageView)::Tuple{Float32,Float32} =
    view.picture === nothing ? (0.0f0, 0.0f0) : picture_size(view.picture)

function apply_layout(view::SvgImageView, x::Float32, y::Float32, width::Float32, height::Float32)
    view.picture === nothing && return (x, y, 0.0f0, 0.0f0)
    natural_width, natural_height = picture_size(view.picture)
    return fitted_image_box(natural_width, natural_height, view.horizontal_align, view.vertical_align, x, y, width, height)
end

function interpret_view(view::SvgImageView, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    view.picture === nothing && return nothing
    box_x, box_y, box_width, box_height = apply_layout(view, x, y, width, height)
    (box_width > 0 && box_height > 0) || return nothing
    draw_picture(current_backend(), view.picture, box_x, box_y, box_width, box_height, projection_matrix)
end
