# The overlays of the frame being drawn, drawn after the main content. `VoidCallback`s, so drawing
# them is not a dynamic call; each is wrapped as it is added, during the frame.
const OVERLAY_FUNCTIONS = VoidCallback[]

"""
    add_overlay_function(func::Function)

Add a function to be rendered as an overlay after all main content is rendered.
The function should take no arguments and handle its own rendering.
"""
function add_overlay_function(func::F) where {F}  # `where`: specialized on `func`, which it only wraps
    push!(OVERLAY_FUNCTIONS, VoidCallback(func))
end

"""
    render_overlays()

Render all overlay functions and clear the overlay list.
This should be called after all main content is rendered.
"""
function render_overlays()
    for func in OVERLAY_FUNCTIONS
        func()
    end
    empty!(OVERLAY_FUNCTIONS)
end

"""
    clear_overlays()

Clear all pending overlay functions without rendering them.
Useful for cleanup or when aborting rendering.
"""
function clear_overlays()
    empty!(OVERLAY_FUNCTIONS)
end