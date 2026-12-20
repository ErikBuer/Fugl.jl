# GLFW

GLFW.jl moved into Fugl as `Fugl.GLFW`: windows, OpenGL contexts, input and their callbacks. The
library itself still comes from `GLFW_jll`.

```julia
using Fugl: GLFW

window = GLFW.Window(name="probe", resolution=(320, 240), visible=false)
GLFW.SetKeyCallback(window, (window, key, scancode, action, mods) -> println(key))
```

It was taken from GLFW.jl v4.0.1 (JuliaGL/GLFW.jl, commit `7533ba02`), so that it can be changed
here for `juliac --trim`. Licensing is in `License.md`.

## What changed from upstream

**Callbacks are stored so a trimmed program can call them** (`callback.jl`). Upstream keeps each
callback as a `Union{Function,Nothing}` and calls it from one fixed wrapper per kind of callback.
That call is on a value of unknown type, which `--trim` cannot compile, so a trimmed program
would fail at the first key press. Here each callback lives in a `CallbackSlot`: the callback, and
a `@cfunction` pointer compiled for the callback's own type when it is set. GLFW still calls the
fixed wrapper, which calls through the slot's pointer.

For each `@callback`/`@windowcallback Foo(...)`, the macro makes:

- `_FooCallbackCall(callback, params...)`: turns GLFW's arguments into the callback's and calls
  it. A `@cfunction` of it is compiled per callback type, in the setter.
- `_FooCallbackInvoke(slot, params...)`: calls what a slot holds, or nothing when it is empty.
- `_FooCallbackWrapper(params...)`: what GLFW calls. It looks up the slot and invokes it.
- `SetFooCallback(..., callback)`, `SetFooCallback(..., nothing)`: as upstream.

Two things follow from that, and are easy to undo by accident:

- **Never set a callback whose type is only known at run time.** `SetErrorCallback(callback)`
  with `callback::Any` is a dynamic call. `Init` and headless window creation used to restore the
  previous error callback that way; they now put its slot back (`restore_error_callback!`) and
  hand it errors through the slot (`call_error_callback`).
- **Keep argument types concrete.** The window and context hint lists are `NTuple{2,Cint}`
  vectors, not mixes of `UInt32` and `Int`, and `GLFWError.code` is a `Union{ErrorCode,Cint}`,
  not `Union{ErrorCode,Integer}`.

## Two copies of GLFW

A program that also loads the GLFW.jl package has two modules over one `libglfw`. Both work,
but a window belongs to the module that created it: its callbacks are found through GLFW's
window user pointer, which each module fills with its own type. Create windows and set their
callbacks through the same module.
