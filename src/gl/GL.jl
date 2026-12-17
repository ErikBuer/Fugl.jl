"""
    GL

Fugl's OpenGL objects, written directly on ModernGL: shader programs and their uniforms, vertex
buffers and vertex arrays, and textures. It is what Fugl and the applications built on it draw
with — a thin layer, so the distance from a component to its shader stays short.

Every object is owned by the context it was made in (`begin_context!`). Three rules hold:

- **Nothing calls GL from a finalizer.** A finalizer runs on whatever thread collected, at whatever
  point it allocated — between another draw's bind and its draw call, as often as not. An object the
  garbage collector finds unreachable only *queues* its id (`release!`), and the render thread
  deletes the queue once a frame (`delete_released!`), on a frame boundary.
- **An object made for one draw is freed after it** with `free!`, at once, so a frame's buffers do
  not wait for a collection at all.
- **Ids belong to a context.** A queued id of a context that is gone is dropped rather than
  deleted: the driver may have handed the same number to a live object of the current context.
"""
module GL

using ModernGL
using ColorTypes
using ColorTypes.FixedPointNumbers: N0f8, N0f16
using GeometryBasics: Vec, Point, Mat, NgonFace
using FunctionWrappers: FunctionWrapper

include("stats.jl")
include("pending.jl")
include("objects.jl")
include("program.jl")
include("vertex_array.jl")
include("texture.jl")
include("uniforms.jl")

end # module GL
