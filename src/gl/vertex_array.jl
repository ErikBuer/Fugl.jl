"""A buffer of `length` elements on the GPU, bound to `target`."""
mutable struct Buffer
    id::GLuint
    generation::Int
    length::Int
    target::GLenum
end

object_kind(::Buffer) = BUFFER_OBJECT

"""
    Buffer(data; target=GL_ARRAY_BUFFER, usage=GL_DYNAMIC_DRAW)

Upload `data` into a new buffer. `data` is rooted for the upload: the driver reads it through a
pointer, and a pointer alone does not keep an array from being collected.
"""
function Buffer(data::Vector{T}; target::GLenum=GL_ARRAY_BUFFER, usage::GLenum=GL_DYNAMIC_DRAW) where {T}
    isbitstype(T) || error("A GL buffer holds plain bits, not $T.")
    id = Ref{GLuint}(0)
    glGenBuffers(1, id)
    glBindBuffer(target, id[])
    GC.@preserve data glBufferData(target, sizeof(data), pointer(data), usage)
    glBindBuffer(target, 0)
    return owned!(Buffer(id[], CONTEXT_GENERATION[], length(data), target))
end

"""One vertex attribute of a program, by location, and the buffer it reads."""
struct VertexAttribute
    name::Symbol
    location::GLint
    components::GLint
    component_type::GLenum
    buffer::Buffer
end

"""
    generate_buffers(program; name = values, ...) -> Vector{VertexAttribute}

A buffer per vertex attribute of `program`, by its name in the shader. A vector gives a value per
vertex, and every vector must be as long as the first; anything else is one value for every vertex.
A name the program has no active attribute of is an error, as are vectors of different lengths —
an attribute left unbound reads GL's default `(0, 0, 0, 1)` and draws as corrupt geometry with no
error anywhere.
"""
function generate_buffers(program::Program; attributes...)::Vector{VertexAttribute}
    # The attributes are of different types, so a loop over them would see a `Union` and dispatch
    # each call as the program runs. `map` over the tuples is unrolled: one call per attribute,
    # each compiled for its own type.
    names = keys(attributes)
    data = Tuple(values(attributes))
    lengths = map(value -> value isa AbstractVector ? length(value) : -1, data)
    reference = findfirst(>=(0), lengths)
    vertex_count = reference === nothing ? 0 : lengths[reference]
    for (name, count) in zip(names, lengths)
        count < 0 || count == vertex_count ||
            error("Vertex attribute length mismatch: `$name` has $count elements " *
                  "but `$(names[reference])` has $vertex_count.")
    end
    return VertexAttribute[map((name, value) -> vertex_attribute(program, name, value, vertex_count), names, data)...]
end

function vertex_attribute(program::Program, name::Symbol, value, vertex_count::Int)::VertexAttribute
    location = get(program.attributes, name, GLint(-1))
    location == -1 && error("The program has no vertex attribute `$name`.")
    # A `Vector` is uploaded as it is: `glBufferData` copies it, so a copy here would only be
    # garbage. Any other vector (a view, a range) is collected into one first.
    data = value isa Vector ? value : value isa AbstractVector ? collect(value) : fill(value, vertex_count)
    count_transient_buffer!()
    T = eltype(data)
    return VertexAttribute(name, location, attribute_components(T), component_type(element_type(T)), Buffer(data))
end

attribute_components(::Type{T}) where {T<:Real} = GLint(1)
attribute_components(::Type{T}) where {T<:AbstractVector} = GLint(length(T))
element_type(::Type{T}) where {T<:Real} = T
element_type(::Type{T}) where {T<:AbstractVector} = eltype(T)

component_type(::Type{Float32}) = GL_FLOAT
component_type(::Type{Float64}) = GL_DOUBLE
component_type(::Type{Float16}) = GL_HALF_FLOAT
component_type(::Type{Int32}) = GL_INT
component_type(::Type{UInt32}) = GL_UNSIGNED_INT
component_type(::Type{Int16}) = GL_SHORT
component_type(::Type{UInt16}) = GL_UNSIGNED_SHORT
component_type(::Type{Int8}) = GL_BYTE
component_type(::Type{UInt8}) = GL_UNSIGNED_BYTE

"""
A vertex array: the attributes it reads, the index buffer if it draws by index, and how many
vertices (or indices) one `draw` takes as `mode`.
"""
mutable struct VertexArray
    id::GLuint
    generation::Int
    attributes::Vector{VertexAttribute}
    indices::Union{Buffer,Nothing}
    count::GLint
    mode::GLenum
end

object_kind(::VertexArray) = VERTEX_ARRAY_OBJECT

"""
    VertexArray(attributes, mode=GL_TRIANGLES)
    VertexArray(attributes, triangles::Vector{NgonFace{3,UInt32}})

A vertex array drawing every vertex in order as `mode`, or the triangles given by zero-based index.
"""
function VertexArray(attributes::Vector{VertexAttribute}, mode::GLenum=GL_TRIANGLES)
    vertex_count = isempty(attributes) ? 0 : first(attributes).buffer.length
    return vertex_array(attributes, nothing, GLint(vertex_count), mode)
end

function VertexArray(attributes::Vector{VertexAttribute}, triangles::Vector{NgonFace{3,UInt32}})
    indices = Buffer(triangles; target=GL_ELEMENT_ARRAY_BUFFER)
    return vertex_array(attributes, indices, GLint(3 * length(triangles)), GL_TRIANGLES)
end

function vertex_array(attributes::Vector{VertexAttribute}, indices::Union{Buffer,Nothing}, count::GLint, mode::GLenum)
    id = Ref{GLuint}(0)
    glGenVertexArrays(1, id)
    glBindVertexArray(id[])
    for attribute in attributes
        glBindBuffer(GL_ARRAY_BUFFER, attribute.buffer.id)
        glVertexAttribPointer(attribute.location, attribute.components, attribute.component_type, GL_FALSE, 0, C_NULL)
        glEnableVertexAttribArray(attribute.location)
    end
    # The element buffer binding is part of the vertex array's state, so it stays bound.
    indices === nothing || glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, indices.id)
    glBindVertexArray(0)
    glBindBuffer(GL_ARRAY_BUFFER, 0)
    return owned!(VertexArray(id[], CONTEXT_GENERATION[], attributes, indices, count, mode))
end

"""
    update_indices!(vao, triangles)

Replace an indexed vertex array's triangles, in place: for an order that changes from draw to draw,
such as translucent triangles sorted back to front. Leaves no vertex array bound.
"""
function update_indices!(vao::VertexArray, triangles::Vector{NgonFace{3,UInt32}})
    indices = vao.indices
    indices === nothing && throw(ArgumentError("this vertex array draws its vertices in order, not by index"))
    flush_pending!()
    # The element buffer binding is the vertex array's state: bound, it is the one written.
    glBindVertexArray(vao.id)
    GC.@preserve triangles glBufferData(GL_ELEMENT_ARRAY_BUFFER, sizeof(triangles), pointer(triangles), GL_DYNAMIC_DRAW)
    glBindVertexArray(0)
    indices.length = length(triangles)
    vao.count = GLint(3 * length(triangles))
    return vao
end

bind(vao::VertexArray) = glBindVertexArray(vao.id)
unbind(::VertexArray) = glBindVertexArray(0)

"""Draw the bound vertex array's vertices, or its triangles by index."""
function draw(vao::VertexArray)
    flush_pending_before_draw!()
    count_draw!()
    if vao.indices === nothing
        glDrawArrays(vao.mode, 0, vao.count)
    else
        glDrawElements(vao.mode, vao.count, GL_UNSIGNED_INT, C_NULL)
    end
    return nothing
end

"""
Draw the bound indexed vertex array's `triangles` (a range of its index buffer, in triangles), so
one array sorted once can be drawn in runs with other things between them.
"""
function draw(vao::VertexArray, triangles::UnitRange{Int})
    vao.indices === nothing && throw(ArgumentError("only an indexed vertex array draws a range of triangles"))
    isempty(triangles) && return nothing
    flush_pending_before_draw!()
    count_draw!()
    offset = Ptr{Cvoid}(3 * (first(triangles) - 1) * sizeof(UInt32))
    glDrawElements(vao.mode, GLint(3 * length(triangles)), GL_UNSIGNED_INT, offset)
    return nothing
end

"""Delete a vertex array made for one draw, and the buffers it owns, now (see `free!`)."""
function free_vertex_array!(vao::VertexArray)
    free!(vao)
    for attribute in vao.attributes
        free!(attribute.buffer)
    end
    vao.indices === nothing || free!(vao.indices)
    return nothing
end
