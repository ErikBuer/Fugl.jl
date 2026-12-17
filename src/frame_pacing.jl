"""
Frames drawn after anything wakes the loop, so a change made inside one frame reaches the screen.
"""
const SETTLE_FRAMES = 3

"""
Longest the loop stays in GLFW before yielding to Julia's event loop [s]. A slice that ends with
nothing asked for draws nothing; it costs microseconds.
"""
const EVENT_LOOP_SLICE_S = 0.02

"""
Set when the next frame should be drawn whatever the clock says; cleared as the loop reads it.
"""
const REDRAW_REQUESTED = Threads.Atomic{Bool}(true)

"""
The `time()` the next frame is wanted at, as asked by the frame just drawn; `Inf` when none is.
"""
const NEXT_REDRAW_DEADLINE = Threads.Atomic{Float64}(Inf)

"""
Whether a window loop is waiting on GLFW, so a wake may post it an event. Read and changed under
`WAKE_LOCK`, so that no wake is still being posted while the window is being destroyed: posting to
a GLFW that has gone away is an error, and GLFW.jl reports errors by throwing through C.
"""
const WAKE_TARGET_OPEN = Ref(false)
const WAKE_LOCK = ReentrantLock()

"""
    request_redraw!()

Ask the window for a new frame (a few, in fact — see `SETTLE_FRAMES`), and wake it if it is waiting.
Safe from any thread, and cheap to call often: only the first request between two frames posts an
event. Without a window it only records the request.
"""
function request_redraw!()::Nothing
    already_requested = Threads.atomic_xchg!(REDRAW_REQUESTED, true)
    already_requested && return nothing
    lock(WAKE_LOCK) do
        WAKE_TARGET_OPEN[] && GLFW.PostEmptyEvent()
    end
    return nothing
end

"""
Set by [`close_window!`](@ref); the window loop ends when it reads it. Cleared as `run` opens a window.
"""
const CLOSE_REQUESTED = Threads.Atomic{Bool}(false)

"""
    close_window!()

Close the window opened by [`run`](@ref Fugl.run), as its own close button would: the frame being
drawn finishes, the window goes away, and `run` returns to its caller. Only the window closes, not
Julia, so state kept outside the UI function (in a `Ref` or a struct of your own) still holds what
was entered, ready to read after `run` returns. Use it as a button's `on_click` or a
`KeyListener`'s action. Safe from any thread; without a window it does nothing.

```julia
name = Ref(EditorState(""))
Fugl.run() do
    Column(
        TextField(name[]; on_state_change=(s) -> name[] = s),
        TextButton("Close"; on_click=close_window!),
    )
end
println("Entered: ", name[].text)
```
"""
function close_window!()::Nothing
    CLOSE_REQUESTED[] = true
    request_redraw!()  # Wake a waiting loop so it closes now, not at the idle redraw.
    return nothing
end

"""
Whether the loop should end: the window was closed by the user or asked to close by
[`close_window!`](@ref).
"""
window_should_close(window::GLFW.Window)::Bool = CLOSE_REQUESTED[] || GLFW.WindowShouldClose(window)

"""
    request_redraw_after!(seconds)

Ask for a frame `seconds` from now, for something drawn from the clock. Call it from the frame that
draws that thing; the earliest request of a frame wins, and requests do not outlive the frame that
made them. `request_redraw_after!(0)` asks for the very next frame, as an easing still on its way does.
"""
function request_redraw_after!(seconds::Real)::Nothing
    Threads.atomic_min!(NEXT_REDRAW_DEADLINE, time() + max(Float64(seconds), 0.0))
    return nothing
end

"""
    @spawn_redrawing expr

`Threads.@spawn expr`, asking the window for a frame when the task ends, however it ends — for a
task whose result the window picks up on the frame after it lands.
"""
macro spawn_redrawing(expr)
    return quote
        Threads.@spawn try
            $(esc(expr))
        finally
            request_redraw!()
        end
    end
end

"""
Open the window to wakes from other threads, or close it before the window is destroyed.
"""
function set_wake_target_open!(open::Bool)::Nothing
    lock(WAKE_LOCK) do
        WAKE_TARGET_OPEN[] = open
    end
    return nothing
end

"""
Begin a frame's requests for time: whatever the previous frame asked for, it is being drawn now.
"""
begin_redraw_requests!()::Nothing = (NEXT_REDRAW_DEADLINE[]=Inf; nothing)

"""
    wait_for_next_frame(window, frames_owed, idle_redraw_interval) -> frames_owed

Process the window's events, waiting for a reason to draw first unless a frame is still owed, and
return how many frames are owed now. The wait ends at the first request, at the frame a clock asked
for, when the window is asked to close, or after `idle_redraw_interval` seconds.
"""
function wait_for_next_frame(window::GLFW.Window, frames_owed::Int, idle_redraw_interval::Float64)::Int
    if Threads.atomic_xchg!(REDRAW_REQUESTED, false)
        frames_owed = max(frames_owed, SETTLE_FRAMES)
    end

    if frames_owed > 0
        GLFW.PollEvents()
    else
        idle_deadline = time() + idle_redraw_interval
        while !REDRAW_REQUESTED[] && !window_should_close(window)
            remaining = min(NEXT_REDRAW_DEADLINE[], idle_deadline) - time()
            if remaining <= 0.0
                GLFW.PollEvents()
                break
            end
            slice = min(remaining, EVENT_LOOP_SLICE_S)
            @gcsafe_syscall ccall((:glfwWaitEventsTimeout, GLFW.libglfw), Cvoid, (Cdouble,), slice)
            yield()
        end
        # Woken by a request, the clock or the safety net: each is worth a frame.
        frames_owed = 1
    end

    if Threads.atomic_xchg!(REDRAW_REQUESTED, false)
        frames_owed = max(frames_owed, SETTLE_FRAMES)
    end
    return frames_owed
end

"""
Ask for frames whenever the window changes in a way no input callback hears: exposed, resized,
rescaled, focused, iconified, or left by the pointer (so a hover ends). GLFW keeps one callback of
each kind per window; these are the loop's.
"""
function install_redraw_callbacks!(window::GLFW.Window)::Nothing
    GLFW.SetWindowRefreshCallback(window, (_) -> request_redraw!())
    GLFW.SetFramebufferSizeCallback(window, (_, _, _) -> request_redraw!())
    GLFW.SetWindowContentScaleCallback(window, (_, _, _) -> request_redraw!())
    GLFW.SetWindowFocusCallback(window, (_, _) -> request_redraw!())
    GLFW.SetWindowIconifyCallback(window, (_, _) -> request_redraw!())
    GLFW.SetCursorEnterCallback(window, (_, _) -> request_redraw!())
    return nothing
end
