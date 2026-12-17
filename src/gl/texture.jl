"""
A texture made from a `Matrix{T}`. Its first dimension runs across the texture and its second up
it: `size(texture)` is the matrix's `size`, which for an image read as `(height, width)` means the
texture holds it transposed, and the drawing code samples it accordingly.
"""
mutable struct Texture{T,N}
    id::GLuint
    generation::Int
    target::GLenum
    size::NTuple{N,Int}
    internal_format::GLenum
    format::GLenum
    pixel_type::GLenum
end

object_kind(::Texture) = TEXTURE_OBJECT

Base.size(texture::Texture) = texture.size

"""
    Texture(pixels::Matrix; minfilter, magfilter=minfilter, x_repeat=:clamp_to_edge,
            y_repeat=x_repeat, mipmap=false)

Upload `pixels` — numbers, grays or RGB(A)/BGR(A) colours — into a new texture. Filters are
`:nearest`, `:linear` or a mipmap filter such as `:linear_mipmap_linear` (with `mipmap=true`);
`minfilter` defaults to `:linear`, `:nearest` for integers. Repeats are `:clamp_to_edge`, `:repeat`
or `:mirrored_repeat`.
"""
function Texture(pixels::Matrix{T};
    minfilter::Symbol=(element_type(T) <: Integer ? :nearest : :linear),
    magfilter::Symbol=minfilter,
    x_repeat::Symbol=:clamp_to_edge,
    y_repeat::Symbol=x_repeat,
    mipmap::Bool=false
) where {T}
    format, channels = pixel_format(T)
    component = element_type(T)
    internal_format = texture_internal_format(Val(channels), component)
    pixel_type = component_type(raw_type(component))
    id = Ref{GLuint}(0)
    glGenTextures(1, id)
    glBindTexture(GL_TEXTURE_2D, id[])
    set_unpack_alignment()
    width, height = size(pixels)
    GC.@preserve pixels glTexImage2D(GL_TEXTURE_2D, 0, internal_format, width, height, 0, format, pixel_type, pixels)
    mipmap && glGenerateMipmap(GL_TEXTURE_2D)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, texture_parameter(minfilter))
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, texture_parameter(magfilter))
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, texture_parameter(x_repeat))
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, texture_parameter(y_repeat))
    glBindTexture(GL_TEXTURE_2D, 0)
    texture = Texture{T,2}(id[], CONTEXT_GENERATION[], GL_TEXTURE_2D, (width, height), internal_format, format, pixel_type)
    return owned!(texture)
end

"""Rows are packed tightly: a matrix of 3-byte pixels is not padded to four bytes a row."""
function set_unpack_alignment()
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1)
    glPixelStorei(GL_UNPACK_ROW_LENGTH, 0)
    glPixelStorei(GL_UNPACK_SKIP_PIXELS, 0)
    glPixelStorei(GL_UNPACK_SKIP_ROWS, 0)
    return nothing
end

"""The GL format of a pixel type and its number of channels."""
pixel_format(::Type{<:Real}) = (GL_RED, 1)
pixel_format(::Type{<:AbstractGray}) = (GL_RED, 1)
pixel_format(::Type{<:TransparentGray}) = (GL_RG, 2)
pixel_format(::Type{<:RGB}) = (GL_RGB, 3)
pixel_format(::Type{<:BGR}) = (GL_BGR, 3)
pixel_format(::Type{<:RGBA}) = (GL_RGBA, 4)
pixel_format(::Type{<:BGRA}) = (GL_BGRA, 4)

element_type(::Type{T}) where {T<:Colorant} = eltype(T)

raw_type(::Type{T}) where {T<:Real} = T
raw_type(::Type{N0f8}) = UInt8
raw_type(::Type{N0f16}) = UInt16

texture_internal_format(::Val{1}, ::Type{N0f8}) = GL_R8
texture_internal_format(::Val{2}, ::Type{N0f8}) = GL_RG8
texture_internal_format(::Val{3}, ::Type{N0f8}) = GL_RGB8
texture_internal_format(::Val{4}, ::Type{N0f8}) = GL_RGBA8
texture_internal_format(::Val{1}, ::Type{N0f16}) = GL_R16
texture_internal_format(::Val{2}, ::Type{N0f16}) = GL_RG16
texture_internal_format(::Val{3}, ::Type{N0f16}) = GL_RGB16
texture_internal_format(::Val{4}, ::Type{N0f16}) = GL_RGBA16
texture_internal_format(::Val{1}, ::Type{Float32}) = GL_R32F
texture_internal_format(::Val{2}, ::Type{Float32}) = GL_RG32F
texture_internal_format(::Val{3}, ::Type{Float32}) = GL_RGB32F
texture_internal_format(::Val{4}, ::Type{Float32}) = GL_RGBA32F

function texture_parameter(name::Symbol)::GLint
    name == :nearest && return GL_NEAREST
    name == :linear && return GL_LINEAR
    name == :nearest_mipmap_nearest && return GL_NEAREST_MIPMAP_NEAREST
    name == :linear_mipmap_nearest && return GL_LINEAR_MIPMAP_NEAREST
    name == :nearest_mipmap_linear && return GL_NEAREST_MIPMAP_LINEAR
    name == :linear_mipmap_linear && return GL_LINEAR_MIPMAP_LINEAR
    name == :clamp_to_edge && return GL_CLAMP_TO_EDGE
    name == :repeat && return GL_REPEAT
    name == :mirrored_repeat && return GL_MIRRORED_REPEAT
    error("Unknown texture parameter `:$name`.")
end

bind(texture::Texture) = (flush_pending!(); count_texture_bind!(); glBindTexture(texture.target, texture.id))
unbind(texture::Texture) = glBindTexture(texture.target, 0)

"""
    texsubimage(texture, pixels, xrange, yrange)

Replace the part of `texture` at `xrange` × `yrange` (one-based, in the matrix's dimensions) with
`pixels`. The texture must be bound.
"""
function texsubimage(texture::Texture{T,2}, pixels::Matrix{T}, xrange::UnitRange, yrange::UnitRange) where {T}
    flush_pending!()
    set_unpack_alignment()
    GC.@preserve pixels glTexSubImage2D(texture.target, 0, first(xrange) - 1, first(yrange) - 1,
        length(xrange), length(yrange), texture.format, texture.pixel_type, pixels)
    return nothing
end

"""
    update!(texture, pixels)

Rewrite all of `texture` with `pixels`, reallocating it when their size differs.
"""
function update!(texture::Texture{T,2}, pixels::Matrix{T}) where {T}
    bind(texture)
    if size(pixels) == texture.size
        texsubimage(texture, pixels, 1:size(pixels, 1), 1:size(pixels, 2))
    else
        set_unpack_alignment()
        width, height = size(pixels)
        GC.@preserve pixels glTexImage2D(texture.target, 0, texture.internal_format, width, height, 0,
            texture.format, texture.pixel_type, pixels)
        texture.size = (width, height)
    end
    unbind(texture)
    return nothing
end
