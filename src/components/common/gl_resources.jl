"""
    with_vao(f, vao)

Bind `vao`, run `f()`, and unbind + `retire!` it afterwards — even if `f` throws.

Hand-writing `bind`/`draw`/`unbind`/`retire!` leaves the retirement on the happy path only. A
throw between creation and `retire!` (a bad attribute name, say) skips it and leaves the VAO and its
buffers for the garbage collector to find, a collection later; the frame loop logs and continues
past such a throw, so it would recur every frame.
"""
function with_vao(f::F, vao::GL.VertexArray) where {F}
    GL.bind(vao)
    try
        f()
    finally
        GL.unbind(vao)
        retire!(vao)
    end
end

"""
Set to `false` to stop retiring per-draw GL objects immediately after their draw call.

Diagnostic switch. `retire!` deletes buffers on the line after `GL.draw`, which is legal — GL is
required to keep a deleted object's storage alive until the commands referencing it retire — but a
driver that does not honour that (Apple's deprecated GL being the suspect) would have every draw
racing its own deletion, and geometry would read freed storage as zeros: vertices collapsed onto
the window origin. With it off, the objects are deleted on a later frame boundary instead
(`GL.delete_released!`), once the garbage collector finds them.
"""
const RETIRE_IMMEDIATELY = Ref(true)

"""
    retire!(vao)
    retire!(texture)

Delete a GL object made for one draw now, rather than waiting for the garbage collector. Call it
after the draw command has been issued. Safe to call twice, and a no-op without a live GL context.
A vertex array takes its buffers with it.

Only for objects the caller owns exclusively. Anything cached across frames (an atlas texture, a
retained VAO, a decoded image) must not be passed here.
"""
function retire!(vao::GL.VertexArray)
    gl_active() || return nothing
    RETIRE_IMMEDIATELY[] || return nothing
    GL.free_vertex_array!(vao)
    return nothing
end

function retire!(texture::GL.Texture)
    gl_active() || return nothing
    RETIRE_IMMEDIATELY[] || return nothing
    GL.free!(texture)
    return nothing
end
