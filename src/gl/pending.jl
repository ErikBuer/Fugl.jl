"""
Whether drawing has been recorded but not yet issued (Fugl's flat batch, `flat_batch.jl`). Quads
are recorded against the GL state of the moment they were drawn — program aside, which the flush
binds itself: the framebuffer, viewport, scissor, blend rule and the contents of the textures they
sample. Anything about to change one of those calls [`flush_pending!`](@ref) first, so the
recorded quads are drawn exactly as they would have been one by one.
"""
const DRAW_PENDING = Ref(false)

"""
    draw_pending()

Draw the recorded work. Declared here and defined by Fugl (`flat_batch.jl`), which owns the
batch: a function this module calls and Fugl gives a method, so the call is static and nothing
has to be installed at run time.
"""
function draw_pending end

"""
    flush_pending!()

Draw whatever has been recorded and not yet drawn. Cheap when nothing is: one flag. Called by
this module before binding a program or a texture, writing to a texture or deleting an object, and
by Fugl before every framebuffer, viewport, scissor, blend or clear change and every read-back.
"""
@inline function flush_pending!()
    DRAW_PENDING[] || return nothing
    DRAW_PENDING[] = false
    draw_pending()
    return nothing
end

"""
    flush_pending_before_draw!()

[`flush_pending!`](@ref) for a draw call about to be made by code that has bound its own program
and textures: what was recorded since is drawn first, and that code's program and unit-0 texture
are bound again afterwards. Only when something is waiting, which a draw following its own bind
almost never finds.
"""
@inline function flush_pending_before_draw!()
    DRAW_PENDING[] || return nothing
    restore_after_flush()
    return nothing
end

@noinline function restore_after_flush()
    DRAW_STATS.late_flushes += 1
    program = Ref{GLint}(0)
    glGetIntegerv(GL_CURRENT_PROGRAM, program)
    active = Ref{GLint}(0)
    glGetIntegerv(GL_ACTIVE_TEXTURE, active)
    glActiveTexture(GL_TEXTURE0)
    texture = Ref{GLint}(0)
    glGetIntegerv(GL_TEXTURE_BINDING_2D, texture)
    vertex_array = Ref{GLint}(0)
    glGetIntegerv(GL_VERTEX_ARRAY_BINDING, vertex_array)
    flush_pending!()
    glUseProgram(GLuint(program[]))
    glActiveTexture(GL_TEXTURE0)
    glBindTexture(GL_TEXTURE_2D, GLuint(texture[]))
    glActiveTexture(GLenum(active[]))
    glBindVertexArray(GLuint(vertex_array[]))
    return nothing
end
