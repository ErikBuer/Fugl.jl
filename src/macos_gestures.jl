const OBJC_RUNTIME = "/usr/lib/libobjc.A.dylib"

"""
How many points one unit of a trackpad's scroll delta is. GLFW hands precise deltas over at a tenth
of what Cocoa reports (`scrollingDeltaX * 0.1`), so multiplying by this gives back the distance the
fingers moved, in points — the distance a view following them should move.
"""
const PRECISE_SCROLL_POINTS = 10.0f0

const NS_EVENT_TYPE_SCROLL_WHEEL = 22

objc_get_class(name::String)::Ptr{Cvoid} = ccall((:objc_getClass, OBJC_RUNTIME), Ptr{Cvoid}, (Cstring,), name)
objc_sel(name::String)::Ptr{Cvoid} = ccall((:sel_registerName, OBJC_RUNTIME), Ptr{Cvoid}, (Cstring,), name)
objc_send_id(receiver::Ptr{Cvoid}, selector::String)::Ptr{Cvoid} =
    ccall((:objc_msgSend, OBJC_RUNTIME), Ptr{Cvoid}, (Ptr{Cvoid}, Ptr{Cvoid}), receiver, objc_sel(selector))

"""
Whether the scroll GLFW is reporting right now came from a trackpad (or a Magic Mouse) rather than
a notched wheel. GLFW calls the scroll callback while Cocoa is still dispatching the event, so
`[NSApp currentEvent]` is that event. Always `false` off macOS, where nothing tells the two apart.
"""
function current_scroll_is_precise()::Bool
    Sys.isapple() || return false
    app = objc_send_id(objc_get_class("NSApplication"), "sharedApplication")
    app == C_NULL && return false
    event = objc_send_id(app, "currentEvent")
    event == C_NULL && return false
    event_type = ccall((:objc_msgSend, OBJC_RUNTIME), Culong, (Ptr{Cvoid}, Ptr{Cvoid}), event, objc_sel("type"))
    event_type == NS_EVENT_TYPE_SCROLL_WHEEL || return false
    precise = ccall((:objc_msgSend, OBJC_RUNTIME), UInt8, (Ptr{Cvoid}, Ptr{Cvoid}), event, objc_sel("hasPreciseScrollingDeltas"))
    return precise != 0
end

"""The input state a pinch is added to, set by `install_macos_gestures!`."""
const MAGNIFY_INPUT_STATE = Ref{Union{Nothing,InputState}}(nothing)

function magnify_with_event(self::Ptr{Cvoid}, cmd::Ptr{Cvoid}, event::Ptr{Cvoid})::Cvoid
    state = MAGNIFY_INPUT_STATE[]
    state === nothing && return nothing
    magnification = ccall((:objc_msgSend, OBJC_RUNTIME), Cdouble, (Ptr{Cvoid}, Ptr{Cvoid}), event, objc_sel("magnification"))
    state.magnification += Float32(magnification)
    request_redraw!()
    return nothing
end

"""
Teach GLFW's content view to hear a pinch, adding each one to `mouse_state.magnification`. The
method is added to GLFW's own view class (`GLFWContentView`), so it relies on that name: if a GLFW
release renames the class, pinching does nothing and everything else carries on.
"""
function install_macos_gestures!(mouse_state::InputState)
    Sys.isapple() || return nothing
    MAGNIFY_INPUT_STATE[] = mouse_state
    view_class = objc_get_class("GLFWContentView")
    view_class == C_NULL && return nothing
    implementation = @cfunction(magnify_with_event, Cvoid, (Ptr{Cvoid}, Ptr{Cvoid}, Ptr{Cvoid}))
    # Fails harmlessly if the class already has the method (a second window, a second `run`).
    ccall((:class_addMethod, OBJC_RUNTIME), UInt8, (Ptr{Cvoid}, Ptr{Cvoid}, Ptr{Cvoid}, Cstring),
        view_class, objc_sel("magnifyWithEvent:"), implementation, "v@:@")
    return nothing
end
