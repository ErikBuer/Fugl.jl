"""
    vert"…", frag"…"

A shader's stage and source, as `Program` takes them: `const my_vertex_shader = GL.vert\"\"\"…\"\"\"`.
"""
macro vert_str(source::AbstractString)
    return :((GL_VERTEX_SHADER, $source))
end

macro frag_str(source::AbstractString)
    return :((GL_FRAGMENT_SHADER, $source))
end

"""
A linked shader program, with the location of every active uniform and vertex attribute by name.
An array's name is its own, without `[0]`.
"""
mutable struct Program
    id::GLuint
    generation::Int
    uniforms::Dict{Symbol,GLint}
    attributes::Dict{Symbol,GLint}
end

object_kind(::Program) = PROGRAM_OBJECT

"""
    Program(shaders...)

Compile each `(stage, source)` — what `vert"…"` and `frag"…"` give — and link them. A shader that
does not compile or a program that does not link is an error carrying the driver's log.
"""
function Program(shaders::Tuple{GLenum,String}...)
    id = glCreateProgram()
    id == 0 && error("glCreateProgram failed: is an OpenGL context current?")
    # A loop, not `map`: a program can be compiled for "one or more" shaders, a tuple of no
    # fixed length, which `map` over does not resolve when compiled ahead of time.
    shader_ids = GLuint[compiled_shader(shader) for shader in shaders]
    for shader_id in shader_ids
        glAttachShader(id, shader_id)
    end
    glLinkProgram(id)
    # Attached shaders live as long as the program; deleting them now only marks them so.
    for shader_id in shader_ids
        glDeleteShader(shader_id)
    end
    if program_parameter(id, GL_LINK_STATUS) != GL_TRUE
        log = program_info_log(id)
        glDeleteProgram(id)
        error("Shader program did not link:\n$log")
    end
    uniforms = active_locations(id, GL_ACTIVE_UNIFORMS, glGetActiveUniform, glGetUniformLocation)
    attributes = active_locations(id, GL_ACTIVE_ATTRIBUTES, glGetActiveAttrib, glGetAttribLocation)
    return owned!(Program(id, CONTEXT_GENERATION[], uniforms, attributes))
end

function compiled_shader((stage, source)::Tuple{GLenum,String})::GLuint
    id = glCreateShader(stage)
    id == 0 && error("glCreateShader failed: is an OpenGL context current?")
    source_pointer = Ref{Ptr{GLchar}}(pointer(source))
    source_length = Ref{GLint}(sizeof(source))
    GC.@preserve source glShaderSource(id, 1, source_pointer, source_length)
    glCompileShader(id)
    status = Ref{GLint}(0)
    glGetShaderiv(id, GL_COMPILE_STATUS, status)
    if status[] != GL_TRUE
        log = info_log(id, glGetShaderiv, glGetShaderInfoLog)
        glDeleteShader(id)
        error("Shader did not compile:\n$log\n$(numbered_lines(source))")
    end
    return id
end

function program_parameter(id::GLuint, parameter::GLenum)::GLint
    value = Ref{GLint}(0)
    glGetProgramiv(id, parameter, value)
    return value[]
end

program_info_log(id::GLuint) = info_log(id, glGetProgramiv, glGetProgramInfoLog)

function info_log(id::GLuint, get_parameter, get_log)::String
    log_length = Ref{GLint}(0)
    get_parameter(id, GL_INFO_LOG_LENGTH, log_length)
    log_length[] <= 0 && return ""
    buffer = Vector{UInt8}(undef, log_length[])
    written = Ref{GLsizei}(0)
    get_log(id, log_length[], written, buffer)
    return String(buffer[1:written[]])
end

function numbered_lines(source::String)::String
    # Padded by hand: `lpad` goes through `repeat(::String, ::Int)`, which `juliac --trim` does not
    # compile, and a shader that fails to compile is no reason for a program to fail to build.
    io = IOBuffer()
    for (number, line) in enumerate(eachsplit(source, '\n'))
        number > 1 && print(io, '\n')
        for _ in ndigits(number):3
            print(io, ' ')
        end
        print(io, number, "  ", line)
    end
    return String(take!(io))
end

"""
Every active uniform's (or attribute's) location by name, read once when the program is linked —
so setting one during a draw is a dictionary lookup.
"""
function active_locations(id::GLuint, count_parameter::GLenum, get_active, get_location)::Dict{Symbol,GLint}
    locations = Dict{Symbol,GLint}()
    count = program_parameter(id, count_parameter)
    name_buffer = Vector{UInt8}(undef, 256)
    name_length = Ref{GLsizei}(0)
    element_count = Ref{GLint}(0)
    element_type = Ref{GLenum}(0)
    for index in 0:count-1
        get_active(id, index, length(name_buffer), name_length, element_count, element_type, name_buffer)
        name = String(name_buffer[1:name_length[]])
        location = get_location(id, name)
        locations[Symbol(replace(name, "[0]" => ""))] = location
    end
    return locations
end

bind(program::Program) = (flush_pending!(); count_program_bind!(UInt32(program.id)); glUseProgram(program.id))
unbind(::Program) = glUseProgram(0)
