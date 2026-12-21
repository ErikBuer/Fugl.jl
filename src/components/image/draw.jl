"""
`texture` stretched over the box at `(x_px, y_px)`, `scaled_width_px` by `scaled_height_px`. The
texture coordinates read a Julia picture matrix (rows down, columns across) the right way up.
"""
function draw_texture_quad(texture::GL.Texture, x_px::Float32, y_px::Float32,
    scaled_width_px::Float32, scaled_height_px::Float32, projection_matrix::Mat4{Float32})

    # Define rectangle vertices
    positions = [
        Point2f(x_px, y_px + scaled_height_px),                   # Bottom-left
        Point2f(x_px + scaled_width_px, y_px + scaled_height_px), # Bottom-right
        Point2f(x_px + scaled_width_px, y_px),                    # Top-right
        Point2f(x_px, y_px),                                      # Top-left
    ]

    # Define texture coordinates
    texturecoordinates = [
        Vec{2,Float32}(1, 0),  # Bottom-right
        Vec{2,Float32}(1, 1),  # Top-right
        Vec{2,Float32}(0, 1),  # Top-left    
        Vec{2,Float32}(0, 0),  # Bottom-left
    ]

    # Define the elements (two triangles forming the rectangle)
    indices = NgonFace{3,UInt32}[
        (0, 1, 2),  # First triangle: bottom-left, bottom-right, top-right
        (2, 3, 0)   # Second triangle: top-right, top-left, bottom-left
    ]

    # Generate buffers and create a Vertex Array Object (VAO)
    vao = GL.VertexArray(
        GL.generate_buffers(
            prog[],
            position=positions,
            texcoord=texturecoordinates
        ),
        indices
    )

    # Bind the shader program
    GL.bind(prog[])

    GL.gluniform(prog[], :mode, QUAD_MODE_TEXTURE)

    # Bind the texture to the shader's sampler2D uniform
    GL.gluniform(prog[], :image, 0, texture)

    GL.gluniform(prog[], :projection, projection_matrix)

    # Bind the VAO and draw the rectangle
    with_vao(vao) do
        GL.draw(vao)
    end
end

"""
Something drawn into a box of the caller's choosing (`draw_picture`) that knows its own size in
points without a GL context (`picture_size`): a bitmap (`RasterPicture`) or a drawing (`SvgPicture`).
"""
abstract type AbstractPicture end

"""
A decoded picture — `pixels` as read, `(rows, columns)`, top row first — and the GL texture drawn
from it, made on its first draw under a GL backend and kept. Unlike `Image`, it is drawn into a box
of the caller's choosing (`draw_picture`) and knows its own size without a GL context
(`picture_size`), so it can be measured headless and exported: a vector backend embeds the pixels.
"""
mutable struct RasterPicture <: AbstractPicture
    pixels::Matrix{RGBA{N0f8}}
    texture::Union{Nothing,GL.Texture{RGBA{N0f8},2}}  # concrete: `GL.Texture` alone is `Texture{T,N}`
    stale::Bool   # `pixels` replaced since the texture was made from them
end

RasterPicture(pixels::Matrix{RGBA{N0f8}}) = RasterPicture(pixels, nothing, false)

"""
Show `pixels` instead: the texture already made is rewritten in place on the next draw, rather than a
new one made — for a picture replaced many times a second, a camera's frames, whose textures would
otherwise wait for the garbage collector to be freed.
"""
function replace_pixels!(picture::RasterPicture, pixels::Matrix{RGBA{N0f8}})::RasterPicture
    picture.pixels = pixels
    picture.stale = true
    return picture
end

"""`(width, height)` in pixels."""
picture_size(picture::RasterPicture)::Tuple{Float32,Float32} =
    (Float32(size(picture.pixels, 2)), Float32(size(picture.pixels, 1)))

"""Draw `picture` stretched over the box `(x, y, width, height)`. Nothing to draw headless."""
draw_picture(::RenderBackend, ::RasterPicture, ::Float32, ::Float32, ::Float32, ::Float32, ::Mat4{Float32}) = nothing

function draw_picture(::GLBackend, picture::RasterPicture, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32})
    if picture.texture === nothing
        picture.texture = GL.Texture(picture.pixels;
            minfilter=:linear, magfilter=:linear, x_repeat=:clamp_to_edge, y_repeat=:clamp_to_edge)
    elseif picture.stale
        GL.update!(picture.texture, picture.pixels)
    end
    picture.stale = false
    texture = picture.texture
    texture === nothing || draw_texture_quad(texture, x, y, width, height, projection_matrix)
end
