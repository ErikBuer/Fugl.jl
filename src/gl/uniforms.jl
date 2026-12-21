"""
    gluniform(program, name, value)
    gluniform(program, name, unit, texture)

Set the uniform `name` of the bound `program`. A name the program has no active uniform of is
ignored: the shader compiler drops uniforms a shader does not use, and setting one must not fail
because of that. A texture is bound to texture `unit` and the sampler set to it.
"""
function gluniform(program::Program, name::Symbol, value)
    location = get(program.uniforms, name, GLint(-1))
    location == -1 && return nothing
    count_uniform!()
    gluniform(location, value)
    return nothing
end

# A method per arity, not `values...`: arguments a method only passes on are compiled for
# `Vararg{Any}`, and the call they go to is then a dynamic dispatch (which `juliac --trim` refuses).
function gluniform(program::Program, name::Symbol, unit::Integer, texture::Texture)
    location = get(program.uniforms, name, GLint(-1))
    location == -1 && return nothing
    count_uniform!()
    gluniform(location, unit, texture)
    return nothing
end

gluniform(location::GLint, x::Float32) = glUniform1f(location, x)
gluniform(location::GLint, x::Float64) = glUniform1d(location, x)
gluniform(location::GLint, x::Union{Bool,Int8,Int16,Int32}) = glUniform1i(location, x)
gluniform(location::GLint, x::Union{UInt8,UInt16,UInt32}) = glUniform1ui(location, x)
gluniform(location::GLint, x::Enum) = glUniform1i(location, GLint(Integer(x)))

gluniform(location::GLint, x::Union{Vec2{Float32},Point2{Float32}}) = glUniform2f(location, x[1], x[2])
gluniform(location::GLint, x::Union{Vec3{Float32},Point3{Float32}}) = glUniform3f(location, x[1], x[2], x[3])
gluniform(location::GLint, x::Vec4{Float32}) = glUniform4f(location, x[1], x[2], x[3], x[4])

gluniform(location::GLint, x::Union{Vec2{Int32},Point2{Int32}}) = glUniform2i(location, x[1], x[2])
gluniform(location::GLint, x::Union{Vec3{Int32},Point3{Int32}}) = glUniform3i(location, x[1], x[2], x[3])
gluniform(location::GLint, x::Vec4{Int32}) = glUniform4i(location, x[1], x[2], x[3], x[4])

gluniform(location::GLint, x::Mat3{Float32}) = uniform_matrix(glUniformMatrix3fv, location, x)
gluniform(location::GLint, x::Mat4{Float32}) = uniform_matrix(glUniformMatrix4fv, location, x)

# A matrix is column-major in Julia and in GL alike, so its bits go across untransposed.
function uniform_matrix(set_uniform, location::GLint, x::Union{Mat3{Float32},Mat4{Float32}})
    boxed = Ref(x)
    GC.@preserve boxed set_uniform(location, 1, GL_FALSE, Ptr{GLfloat}(pointer_from_objref(boxed)))
    return nothing
end

function gluniform(location::GLint, unit::Integer, texture::Texture)
    flush_pending!()
    glActiveTexture(GL_TEXTURE0 + UInt32(unit))
    count_texture_bind!()
    glBindTexture(texture.target, texture.id)
    glUniform1i(location, GLint(unit))
    return nothing
end
