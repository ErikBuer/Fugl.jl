"""
The flat batch: every flat quad the GL backend draws — rectangles, gradient rectangles, rounded
rectangles, glyphs and texture blits — recorded through the base program's layout and drawn
together, in the order recorded, when something needs them drawn (`GL.flush_pending!`).

What a batch shares, and so what ends one: the projection, and the texture its textured quads
sample (untextured quads join any batch). Everything else a quad draws with — framebuffer, viewport,
scissor, blend rule, texture contents — is GL state, and whatever changes it flushes first: binding
a program or texture, writing or deleting a texture (`GL`), and the framebuffer, viewport, scissor,
blend and clear functions here (`gl_context_state.jl`). So the batch draws exactly what drawing each
quad on its own would have, in fewer calls.

A rounded rectangle's border colour, shape and radii go into `shapes`, three RGBA32F texels each,
read by the fragment shader from a buffer texture: they would otherwise ride in every vertex, and
glyphs, which are most quads, need none of it.
"""
mutable struct FlatBatch
    vertices::Vector{Float32}
    shapes::Vector{Float32}
    quad_count::Int
    projection::Mat4{Float32}
    texture::UInt32
    shape_buffer::UInt32
    shape_texture::UInt32
end

const FLAT_BATCH = FlatBatch(Float32[], Float32[], 0, zero(Mat4{Float32}), UInt32(0), UInt32(0), UInt32(0))

"""
Forget the batch and its GL objects without deleting them — for a new context, in which the old
names mean nothing (`initialize_shaders`).
"""
function reset_flat_batch!()
    batch = FLAT_BATCH
    empty!(batch.vertices)
    empty!(batch.shapes)
    batch.quad_count = 0
    batch.texture = 0
    batch.shape_buffer = 0
    batch.shape_texture = 0
    GL.DRAW_PENDING[] = false
    return nothing
end

"""Delete the batch's GL objects, with the context still current (`free_quad_streams!`)."""
function free_flat_batch!()
    batch = FLAT_BATCH
    if gl_active()
        batch.shape_texture != 0 && ModernGL.glDeleteTextures(1, Ref(batch.shape_texture))
        batch.shape_buffer != 0 && ModernGL.glDeleteBuffers(1, Ref(batch.shape_buffer))
    end
    reset_flat_batch!()
end

"""
    begin_flat_quads!(projection, texture) -> FlatBatch

The batch, ready for quads drawn with `projection` and sampling `texture` (0 when they sample
nothing). Draws what it holds first if that is drawn with another projection or texture. Append
four vertices a quad with `push_flat_vertex!`, then count them with `end_flat_quads!`.
"""
function begin_flat_quads!(projection::Mat4{Float32}, texture::UInt32)::FlatBatch
    batch = FLAT_BATCH
    if !GL.DRAW_PENDING[]
        # Nothing waiting (or what was is from a context since gone): start empty.
        empty!(batch.vertices)
        empty!(batch.shapes)
        batch.quad_count = 0
        batch.texture = 0
        batch.projection = projection
    elseif batch.projection != projection || (texture != 0 && batch.texture != 0 && batch.texture != texture)
        GL.flush_pending!()
        batch.projection = projection
    end
    texture != 0 && (batch.texture = texture)
    return batch
end

"""Count `quads` just appended to `batch`, and mark the batch as waiting to be drawn."""
@inline function end_flat_quads!(batch::FlatBatch, quads::Int)
    quads == 0 && return nothing
    batch.quad_count += quads
    GL.DRAW_PENDING[] = true
    return nothing
end

"""
    push_flat_vertex!(vertices, position, color, texcoord, mode, shape=0)

Append one vertex of the base layout (`BASE_QUAD_STREAM`): `mode` is a `QUAD_MODE`, `shape` a
rounded rectangle's first texel (`push_flat_shape!`).
"""
@inline function push_flat_vertex!(vertices::Vector{Float32}, p, c, t, mode::Int32, shape::Int=0)
    # Written in place: `push!` of ten values goes through a varargs tuple that inference widens,
    # which `juliac --trim` refuses.
    n = length(vertices)
    resize!(vertices, n + 10)
    @inbounds begin
        vertices[n+1] = p[1]
        vertices[n+2] = p[2]
        vertices[n+3] = c[1]
        vertices[n+4] = c[2]
        vertices[n+5] = c[3]
        vertices[n+6] = c[4]
        vertices[n+7] = t[1]
        vertices[n+8] = t[2]
        vertices[n+9] = Float32(mode + 1)
        vertices[n+10] = Float32(shape)
    end
    return vertices
end

"""Append a rounded rectangle's three texels to `batch`'s shape data and return the first's index."""
function push_flat_shape!(batch::FlatBatch, border_color::Vec4{Float32}, rect_shape::Vec4{Float32},
    corner_radii::Vec4{Float32})::Int
    index = length(batch.shapes) ÷ 4
    append!(batch.shapes, border_color)  # three appends, not one `push!` of twelve: see `push_flat_vertex!`
    append!(batch.shapes, rect_shape)
    append!(batch.shapes, corner_radii)
    return index
end

const ZERO_TEXCOORDS = ntuple(_ -> Vec2{Float32}(0.0f0, 0.0f0), 4)

"""
    record_flat_quad!(positions, colors, texcoords, mode, projection, texture=0)

Record one quad of four corners, a colour each, four texture coordinates and what it is
(`QUAD_MODE_COLOR`, `QUAD_MODE_TEXTURE`, `QUAD_MODE_GLYPH`).
"""
function record_flat_quad!(positions::RectangleCorners, colors::NTuple{4,Vec4{Float32}},
    texcoords::NTuple{4,Vec2{Float32}}, mode::Int32, projection::Mat4{Float32}, texture::UInt32=UInt32(0))
    batch = begin_flat_quads!(projection, texture)
    for i in 1:4
        push_flat_vertex!(batch.vertices, positions[i], colors[i], texcoords[i], mode)
    end
    end_flat_quads!(batch, 1)
end

record_flat_quad!(positions::RectangleCorners, colors::NTuple{4,Vec4{Float32}}, projection::Mat4{Float32}) =
    record_flat_quad!(positions, colors, ZERO_TEXCOORDS, QUAD_MODE_COLOR, projection)

"""
The `[0,1]` box coordinate of each corner of a rounded rectangle, in the order its corners come
(top-left, bottom-left, bottom-right, top-right).
"""
const ROUNDED_RECT_UVS = (Vec2{Float32}(0.0f0, 1.0f0), Vec2{Float32}(0.0f0, 0.0f0),
    Vec2{Float32}(1.0f0, 0.0f0), Vec2{Float32}(1.0f0, 1.0f0))

"""
    record_rounded_rect!(positions, fill, border_color, rect_shape, corner_radii, projection)

Record a rounded rectangle: its four corners, fill and border colours, shape (width, height,
border width, anti-aliasing width) and corner radii.
"""
record_rounded_rect!(positions::RectangleCorners, fill::Vec4{Float32}, border_color::Vec4{Float32},
    rect_shape::Vec4{Float32}, corner_radii::Vec4{Float32}, projection::Mat4{Float32}) =
    record_rounded_rect!(positions, (fill, fill, fill, fill), border_color, rect_shape, corner_radii, projection)

# A fill per corner, in the corners' order: the shader takes the fill from the interpolated vertex
# colour, so this is a gradient with the rounded rectangle's edge (`draw_rounded_gradient_rectangle`).
function record_rounded_rect!(positions::RectangleCorners, fills::NTuple{4,Vec4{Float32}}, border_color::Vec4{Float32},
    rect_shape::Vec4{Float32}, corner_radii::Vec4{Float32}, projection::Mat4{Float32})
    batch = begin_flat_quads!(projection, UInt32(0))
    shape = push_flat_shape!(batch, border_color, rect_shape, corner_radii)
    for i in 1:4
        push_flat_vertex!(batch.vertices, positions[i], fills[i], ROUNDED_RECT_UVS[i], QUAD_MODE_ROUNDED_RECT, shape)
    end
    end_flat_quads!(batch, 1)
end

function ensure_shape_texture!(batch::FlatBatch)
    batch.shape_texture != 0 && return nothing
    buffer = Ref{UInt32}(0)
    ModernGL.glGenBuffers(1, buffer)
    texture = Ref{UInt32}(0)
    ModernGL.glGenTextures(1, texture)
    ModernGL.glBindBuffer(ModernGL.GL_TEXTURE_BUFFER, buffer[])
    ModernGL.glBufferData(ModernGL.GL_TEXTURE_BUFFER, 16, C_NULL, ModernGL.GL_STREAM_DRAW)
    ModernGL.glBindTexture(ModernGL.GL_TEXTURE_BUFFER, texture[])
    ModernGL.glTexBuffer(ModernGL.GL_TEXTURE_BUFFER, ModernGL.GL_RGBA32F, buffer[])
    ModernGL.glBindTexture(ModernGL.GL_TEXTURE_BUFFER, 0)
    ModernGL.glBindBuffer(ModernGL.GL_TEXTURE_BUFFER, 0)
    batch.shape_buffer = buffer[]
    batch.shape_texture = texture[]
    return nothing
end

"""
Draw what the batch holds, in one call (more only past a stream's capacity), and empty it. Runs
through `GL.flush_pending!`, which has already cleared the waiting flag, so the program bind here
does not flush again. Leaves texture unit 0 active, as every other draw expects.
"""
function flush_flat_batch!()::Nothing
    batch = FLAT_BATCH
    batch.quad_count == 0 && return nothing
    GL.bind(prog[])
    GL.gluniform(prog[], :projection, batch.projection)

    ModernGL.glActiveTexture(ModernGL.GL_TEXTURE0)
    if batch.texture != 0
        GL.count_texture_bind!()
        ModernGL.glBindTexture(ModernGL.GL_TEXTURE_2D, batch.texture)
    end
    GL.gluniform(prog[], :image, Int32(0))

    if !isempty(batch.shapes)
        ensure_shape_texture!(batch)
        shapes = batch.shapes
        ModernGL.glBindBuffer(ModernGL.GL_TEXTURE_BUFFER, batch.shape_buffer)
        GC.@preserve shapes ModernGL.glBufferData(ModernGL.GL_TEXTURE_BUFFER, sizeof(shapes), pointer(shapes),
            ModernGL.GL_STREAM_DRAW)
        ModernGL.glBindBuffer(ModernGL.GL_TEXTURE_BUFFER, 0)
        ModernGL.glActiveTexture(ModernGL.GL_TEXTURE1)
        GL.count_texture_bind!()
        ModernGL.glBindTexture(ModernGL.GL_TEXTURE_BUFFER, batch.shape_texture)
        ModernGL.glActiveTexture(ModernGL.GL_TEXTURE0)
        GL.gluniform(prog[], :shape_data, Int32(1))
    end

    draw_streamed_quads!(BASE_QUAD_STREAM, batch.vertices, batch.quad_count)

    batch.texture != 0 && ModernGL.glBindTexture(ModernGL.GL_TEXTURE_2D, 0)
    empty!(batch.vertices)
    empty!(batch.shapes)
    batch.quad_count = 0
    batch.texture = 0
    return nothing
end

"""
    flush_draws!()

Draw everything recorded and not yet drawn. The frame loop calls it before the frame is shown,
and anything reading pixels back must call it first.
"""
flush_draws!() = GL.flush_pending!()

# What `GL.flush_pending!` calls to draw the recorded work (`gl/pending.jl`).
GL.draw_pending() = flush_flat_batch!()
