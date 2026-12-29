"""
    KeyBinding(key, action)
    KeyBinding(key, modifiers, action)

One shortcut of a [`KeyListener`](@ref): `action()` runs when `key` is pressed with exactly
`modifiers` held (`GLFW.MOD_CONTROL`, `GLFW.MOD_CONTROL | GLFW.MOD_SHIFT`, …; none if left out).

The action is wrapped as the binding is built, at its own type, which is what lets a list of
bindings of different closures trim: `KeyBinding[KeyBinding(GLFW.KEY_A, a), KeyBinding(GLFW.KEY_S,
GLFW.MOD_CONTROL, save)]`. A vector of `(key, modifiers, ::Function)` tuples cannot — each
callback in it is a `Function`, and wrapping one is a dispatch at run time.
"""
struct KeyBinding
    key::Int32
    modifiers::Int32  # 0: no modifier held
    action::VoidCallback
end

KeyBinding(key::Union{GLFW.Key,Integer}, action::F) where {F} = KeyBinding(key, 0, action)  # `F`: an argument only passed on is compiled for `Function` otherwise
KeyBinding(key::Union{GLFW.Key,Integer}, modifiers::Union{Nothing,Integer}, action::F) where {F} =
    KeyBinding(Int32(key), modifiers === nothing ? Int32(0) : Int32(modifiers), wrap_callback(VoidCallback, action))

struct KeyListenerView <: AbstractView
    child::AnyView  # Wrapped component
    # (key, modifiers) => action, modifiers 0 for none. Not `nothing` for none: a tuple holding a
    # `Union` is hashed by a dispatch at run time, which `juliac --trim` rejects.
    key_map::Dict{Tuple{Int32,Int32},VoidCallback}
end

function KeyListenerView(child::AbstractView, bindings::AbstractVector{KeyBinding})
    key_map = Dict{Tuple{Int32,Int32},VoidCallback}()
    for binding in bindings
        key_map[(binding.key, binding.modifiers)] = binding.action
    end
    return KeyListenerView(child, key_map)
end

"""
KeyListener wraps another component and triggers callbacks when specific keys are pressed.
This allows adding keyboard shortcuts to any component.

Usage:
- `KeyListener(my_component, GLFW.KEY_A, () -> println("A pressed"))` Single key
- `KeyListener(my_component, GLFW.KEY_S, GLFW.MOD_CONTROL, () -> save_file())` Single key with modifier
- `KeyListener(my_component, [KeyBinding(GLFW.KEY_A, callback1), KeyBinding(GLFW.KEY_S, GLFW.MOD_CONTROL, callback2)])` Multiple keys
- `KeyListener(my_component, KeyBinding(GLFW.KEY_A, callback1), KeyBinding(GLFW.KEY_B, callback2))` The same, as arguments

The older forms, a vector of `(key, modifiers, callback)` or `(key, callback)` tuples typed
`Function`, still work but do not trim (see [`KeyBinding`](@ref)).
"""
KeyListener(child::AbstractView, target_key::GLFW.Key, on_key_press::F) where {F<:Function} =  # `F`: an argument only passed on is compiled for `Function` otherwise
    KeyListenerView(child, [KeyBinding(target_key, on_key_press)])

# Single key with modifiers
KeyListener(child::AbstractView, target_key::GLFW.Key, modifiers::Union{Int32,UInt16}, on_key_press::F) where {F<:Function} =  # `F`: as above
    KeyListenerView(child, [KeyBinding(target_key, modifiers, on_key_press)])

# Several keys, each with its modifiers
KeyListener(child::AbstractView, bindings::AbstractVector{KeyBinding}) = KeyListenerView(child, bindings)
KeyListener(child::AbstractView, bindings::KeyBinding...) = KeyListenerView(child, collect(KeyBinding, bindings))

# Several keys as tuples of `Function`s: each callback is wrapped by a run-time dispatch, so these do not trim.
KeyListener(child::AbstractView, key_bindings::Vector{Tuple{GLFW.Key,Union{Nothing,Int32},Function}}) =
    KeyListenerView(child, KeyBinding[KeyBinding(key, mods, callback) for (key, mods, callback) in key_bindings])
KeyListener(child::AbstractView, key_bindings::Vector{Tuple{GLFW.Key,Function}}) =
    KeyListenerView(child, KeyBinding[KeyBinding(key, callback) for (key, callback) in key_bindings])

# Measurement functions - just pass through to child
function measure(view::KeyListenerView)::Tuple{Float32,Float32}
    return measure(view.child)
end

function measure_width(view::KeyListenerView, available_height::Float32)::Float32
    return measure_width(view.child, available_height)
end

function measure_height(view::KeyListenerView, available_width::Float32)::Float32
    return measure_height(view.child, available_width)
end

# Rendering - just pass through to child
# TODO consider passing focus state for visual indication. This would require changes to interpret_view signatures.
function interpret_view(view::KeyListenerView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Just render the child - KeyListener is invisible
    interpret_view(view.child, x, y, width, height, projection_matrix, cursor_position, window_size)
end

# Key detection - processes keys only when focused
function detect_click(view::KeyListenerView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32; is_focused::Bool=true)::Union{ClickResult,Nothing}
    # Process keyboard events only when focused
    if !is_focused
        return detect_click(view.child, input_state, x, y, width, height, Int32(parent_z + 1))
    end

    # Check for keyboard events in the input_state
    for key_event in input_state.key_events
        # Check if this is a key press (GLFW.PRESS = 1) 
        if key_event.action == 1  # GLFW.PRESS
            callback = get(view.key_map, (key_event.key, key_event.mods), nothing)
            if callback !== nothing
                callback()
                break  # Found and executed callback, stop processing this key event
            end
        end
    end

    # Forward to child for normal interaction handling
    return detect_click(view.child, input_state, x, y, width, height, Int32(parent_z + 1))
end