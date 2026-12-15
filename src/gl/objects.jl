"""
The context objects are made in now, counted from 1 by `begin_context!`. An object records it, and
its id means something only while it is still the current one.
"""
const CONTEXT_GENERATION = Ref(0)

"""
    begin_context!()

Say that a new context has just been made current. Everything made from here on belongs to it;
ids still queued from the one before are dropped, since that context took its objects with it.
"""
function begin_context!()
    CONTEXT_GENERATION[] += 1
    lock(RELEASED_LOCK) do
        empty!(RELEASED[])
    end
    return nothing
end

"""
The kinds of object, each deleted by its own `glDelete*`.
"""
@enum ObjectKind BUFFER_OBJECT VERTEX_ARRAY_OBJECT TEXTURE_OBJECT PROGRAM_OBJECT

"""
An id the garbage collector let go of, waiting for the render thread to delete it.
"""
struct ReleasedObject
    kind::ObjectKind
    id::GLuint
    generation::Int
end

"""
A spin lock, not a `ReentrantLock`: a finalizer must not block or switch tasks, and one run on the
render thread while it holds a reentrant lock would be let straight in, mid-swap. A finalizer only
ever `trylock`s it (`release!`).
"""
const RELEASED_LOCK = Threads.SpinLock()
const RELEASED = Ref(ReleasedObject[])

"""
    release!(object)

The finalizer of every object here: queue its id for `delete_released!`. It never calls GL. When the
queue is locked it puts itself back to run at the next collection rather than wait.
"""
function release!(object)
    object.id == 0 && return nothing
    if !trylock(RELEASED_LOCK)
        finalizer(release!, object)
        return nothing
    end
    try
        push!(RELEASED[], ReleasedObject(object_kind(object), object.id, object.generation))
    finally
        unlock(RELEASED_LOCK)
    end
    return nothing
end

"""
    delete_released!()

Delete every id the garbage collector let go of that belongs to the current context. Called by the
render thread with its context current, once a frame.
"""
function delete_released!()
    flush_pending!()
    # Allocate before locking: a collection triggered inside would run finalizers that cannot get
    # the lock and so wait for the next one.
    fresh = ReleasedObject[]
    lock(RELEASED_LOCK)
    released = RELEASED[]
    RELEASED[] = fresh
    unlock(RELEASED_LOCK)
    for object in released
        object.generation == CONTEXT_GENERATION[] || continue
        delete_object(object.kind, object.id)
    end
    return nothing
end

function delete_object(kind::ObjectKind, id::GLuint)
    if kind == BUFFER_OBJECT
        glDeleteBuffers(1, Ref(id))
    elseif kind == VERTEX_ARRAY_OBJECT
        glDeleteVertexArrays(1, Ref(id))
    elseif kind == TEXTURE_OBJECT
        glDeleteTextures(1, Ref(id))
    else
        glDeleteProgram(id)
    end
    return nothing
end

"""
    free!(object)

Delete `object` now, with its context current. Its id becomes 0, so its finalizer, which still
runs later, has nothing left to queue. Safe to call twice. An object of a context that is gone is
only forgotten. Only for objects the caller owns alone — never a cached one still in use.
"""
function free!(object)
    object.id == 0 && return nothing
    flush_pending!()
    object.generation == CONTEXT_GENERATION[] && delete_object(object_kind(object), object.id)
    object.id = GLuint(0)
    return nothing
end

"""Make `object` queue its id when the garbage collector lets go of it, and return it."""
function owned!(object)
    finalizer(release!, object)
    return object
end
