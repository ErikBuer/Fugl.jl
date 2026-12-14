"""
One vertex layout's streaming buffer: its attributes as `(location, components)` pairs, packed
interleaved, `floats_per_vertex` floats per vertex. GL objects are made on first use in a context
(`ensure_quad_stream!`) and dropped with it (`reset_quad_streams!`).
"""
mutable struct QuadStream
    attributes::Vector{Tuple{Int,Int}}
    floats_per_vertex::Int
    vao::UInt32
    vbo::UInt32
    ebo::UInt32
    next_vertex::Int
end

QuadStream(attributes::Vector{Tuple{Int,Int}}) =
    QuadStream(attributes, sum(last, attributes), 0, 0, 0, 0)

"""
Quads a stream holds before it is orphaned and refilled. At the base layout's 8 floats a vertex
that is 2 MB, a few frames of a busy UI.
"""
const QUAD_STREAM_CAPACITY_QUADS = 16384

"""
The base program's layout (`vertex_shader`): position, colour, texture coordinate.
"""
const BASE_QUAD_STREAM = QuadStream([(0, 2), (1, 4), (2, 2)])

"""
The rounded and configurable rectangles' layout: position and a `[0,1]` box coordinate.
"""
const UV_QUAD_STREAM = QuadStream([(0, 2), (1, 2)])

"""
Every stream in use, so each is reset and freed with the context. A layout of a caller's own (a
shader outside Fugl) joins with [`register_quad_stream!`](@ref).
"""
const QUAD_STREAMS = QuadStream[BASE_QUAD_STREAM, UV_QUAD_STREAM]

"""
    register_quad_stream!(attributes) -> QuadStream

A stream for a vertex layout of the caller's — `(location, components)` pairs, matching the
`layout(location = …)` its shader pins — reset and freed with Fugl's own.
"""
function register_quad_stream!(attributes::Vector{Tuple{Int,Int}})::QuadStream
    stream = QuadStream(attributes)
    push!(QUAD_STREAMS, stream)
    return stream
end

"""
Scratch for one quad's interleaved vertices, reused by every draw.
"""
const QUAD_VERTEX_SCRATCH = Float32[]

"""
Forget every stream's GL objects without deleting them — for a new context, in which the old
names mean nothing. `initialize_shaders` calls it.
"""
function reset_quad_streams!()
    for stream in QUAD_STREAMS
        stream.vao = 0
        stream.vbo = 0
        stream.ebo = 0
        stream.next_vertex = 0
    end
    return nothing
end

"""
Delete every stream's GL objects. For context teardown, while the context is still current.
"""
function free_quad_streams!()
    if gl_active()
        for stream in QUAD_STREAMS
            stream.vao != 0 && ModernGL.glDeleteVertexArrays(1, Ref(stream.vao))
            stream.vbo != 0 && ModernGL.glDeleteBuffers(1, Ref(stream.vbo))
            stream.ebo != 0 && ModernGL.glDeleteBuffers(1, Ref(stream.ebo))
        end
    end
    reset_quad_streams!()
end

function ensure_quad_stream!(stream::QuadStream)
    stream.vao != 0 && return stream
    vao = Ref{UInt32}(0)
    ModernGL.glGenVertexArrays(1, vao)
    vbo = Ref{UInt32}(0)
    ModernGL.glGenBuffers(1, vbo)
    ebo = Ref{UInt32}(0)
    ModernGL.glGenBuffers(1, ebo)

    ModernGL.glBindVertexArray(vao[])
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, vbo[])
    ModernGL.glBufferData(ModernGL.GL_ARRAY_BUFFER, quad_stream_bytes(stream), C_NULL, ModernGL.GL_STREAM_DRAW)
    stride = Int32(stream.floats_per_vertex * sizeof(Float32))
    offset = 0
    for (location, components) in stream.attributes
        ModernGL.glEnableVertexAttribArray(location)
        ModernGL.glVertexAttribPointer(location, components, ModernGL.GL_FLOAT, ModernGL.GL_FALSE, stride,
            Ptr{Cvoid}(offset * sizeof(Float32)))
        offset += components
    end
    # The two triangles every quad is drawn as, in the order the per-draw quads used, for as many
    # quads as the stream holds: a draw of several quads reads them consecutively from its base
    # vertex.
    indices = Vector{UInt32}(undef, 6 * QUAD_STREAM_CAPACITY_QUADS)
    for q in 0:(QUAD_STREAM_CAPACITY_QUADS-1)
        base = UInt32(4q)
        indices[(6q+1):(6q+6)] .= (base, base + 1, base + 2, base + 2, base + 3, base)
    end
    ModernGL.glBindBuffer(ModernGL.GL_ELEMENT_ARRAY_BUFFER, ebo[])
    GC.@preserve indices ModernGL.glBufferData(ModernGL.GL_ELEMENT_ARRAY_BUFFER, sizeof(indices),
        pointer(indices), ModernGL.GL_STATIC_DRAW)
    ModernGL.glBindVertexArray(0)
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, 0)
    ModernGL.glBindBuffer(ModernGL.GL_ELEMENT_ARRAY_BUFFER, 0)

    stream.vao = vao[]
    stream.vbo = vbo[]
    stream.ebo = ebo[]
    stream.next_vertex = 0
    return stream
end

quad_stream_bytes(stream::QuadStream) =
    QUAD_STREAM_CAPACITY_QUADS * 4 * stream.floats_per_vertex * sizeof(Float32)

"""
    draw_streamed_quads!(stream, vertices, quad_count)

Draw `quad_count` quads whose interleaved vertices — four per quad, `stream.floats_per_vertex`
floats each, corners in the order the quad's two triangles `(0, 1, 2)` and `(2, 3, 0)` expect — are
`vertices`, with whatever program and uniforms the caller has bound. More quads than the stream
holds are drawn in several calls.
"""
function draw_streamed_quads!(stream::QuadStream, vertices::Vector{Float32}, quad_count::Int)
    quad_count < 1 && return nothing
    ensure_quad_stream!(stream)
    floats_per_quad = 4 * stream.floats_per_vertex
    vertex_bytes = stream.floats_per_vertex * sizeof(Float32)

    first_quad = 0
    while first_quad < quad_count
        chunk = min(quad_count - first_quad, QUAD_STREAM_CAPACITY_QUADS)
        ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, stream.vbo)
        if stream.next_vertex + 4chunk > QUAD_STREAM_CAPACITY_QUADS * 4
            # Fresh storage: the draws still reading the old keep it, and every slot is free again.
            ModernGL.glBufferData(ModernGL.GL_ARRAY_BUFFER, quad_stream_bytes(stream), C_NULL, ModernGL.GL_STREAM_DRAW)
            stream.next_vertex = 0
        end
        offset = stream.next_vertex * vertex_bytes
        length_bytes = 4chunk * vertex_bytes
        source_offset = first_quad * floats_per_quad
        destination = ModernGL.glMapBufferRange(ModernGL.GL_ARRAY_BUFFER, offset, length_bytes,
            ModernGL.GL_MAP_WRITE_BIT | ModernGL.GL_MAP_INVALIDATE_RANGE_BIT | ModernGL.GL_MAP_UNSYNCHRONIZED_BIT)
        if destination != C_NULL
            GC.@preserve vertices unsafe_copyto!(Ptr{Float32}(destination), pointer(vertices, source_offset + 1),
                chunk * floats_per_quad)
            ModernGL.glUnmapBuffer(ModernGL.GL_ARRAY_BUFFER)
        else
            GC.@preserve vertices ModernGL.glBufferSubData(ModernGL.GL_ARRAY_BUFFER, offset, length_bytes,
                pointer(vertices, source_offset + 1))
        end
        ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, 0)

        ModernGL.glBindVertexArray(stream.vao)
        ModernGL.glDrawElementsBaseVertex(ModernGL.GL_TRIANGLES, 6chunk, ModernGL.GL_UNSIGNED_INT, C_NULL,
            stream.next_vertex)
        ModernGL.glBindVertexArray(0)
        stream.next_vertex += 4chunk
        first_quad += chunk
    end
    return nothing
end

draw_streamed_quad!(stream::QuadStream, vertices::Vector{Float32}) = draw_streamed_quads!(stream, vertices, 1)

"""
    stream_base_quad!(positions, color, texcoords)

Draw a quad through the base program's layout: four corners, one colour for all of them unless
`colors` gives one each, and four texture coordinates (zeros when the program is not texturing).
"""
function stream_base_quad!(positions::Vector{Point2f}, colors::NTuple{4,Vec4{Float32}},
    texcoords::NTuple{4,Vec2{Float32}}=ntuple(_ -> Vec2{Float32}(0.0f0, 0.0f0), 4))
    scratch = QUAD_VERTEX_SCRATCH
    empty!(scratch)
    for i in 1:4
        p = positions[i]
        c = colors[i]
        t = texcoords[i]
        push!(scratch, p[1], p[2], c[1], c[2], c[3], c[4], t[1], t[2])
    end
    draw_streamed_quad!(BASE_QUAD_STREAM, scratch)
end

"""
    stream_uv_quad!(positions)

Draw a quad through the rounded rectangles' layout: four corners, with the `[0,1]` box coordinate
each corner has always been given (top-left, bottom-left, bottom-right, top-right).
"""
function stream_uv_quad!(positions::Vector{Point2f})
    scratch = QUAD_VERTEX_SCRATCH
    empty!(scratch)
    uvs = ((0.0f0, 1.0f0), (0.0f0, 0.0f0), (1.0f0, 0.0f0), (1.0f0, 1.0f0))
    for i in 1:4
        p = positions[i]
        push!(scratch, p[1], p[2], uvs[i][1], uvs[i][2])
    end
    draw_streamed_quad!(UV_QUAD_STREAM, scratch)
end
