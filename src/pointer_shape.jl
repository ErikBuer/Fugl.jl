"""
The pointer shapes a view can ask for — GLFW's standard cursors
(<https://www.glfw.org/docs/latest/group__shapes.html>), named for what they tell the user.
"""
@enum PointerShape begin
    ArrowPointer
    IBeamPointer
    CrosshairPointer
    PointingHandPointer
    ResizeEWPointer
    ResizeNSPointer
    ResizeNWSEPointer
    ResizeNESWPointer
    MovePointer
    NotAllowedPointer
end

const GLFW_POINTER_SHAPES = Dict{PointerShape,GLFW.StandardCursorShape}(
    ArrowPointer => GLFW.ARROW_CURSOR,
    IBeamPointer => GLFW.IBEAM_CURSOR,
    CrosshairPointer => GLFW.CROSSHAIR_CURSOR,
    PointingHandPointer => GLFW.POINTING_HAND_CURSOR,
    ResizeEWPointer => GLFW.RESIZE_EW_CURSOR,
    ResizeNSPointer => GLFW.RESIZE_NS_CURSOR,
    ResizeNWSEPointer => GLFW.RESIZE_NWSE_CURSOR,
    ResizeNESWPointer => GLFW.RESIZE_NESW_CURSOR,
    MovePointer => GLFW.RESIZE_ALL_CURSOR,
    NotAllowedPointer => GLFW.NOT_ALLOWED_CURSOR,
)

# The shapes GLFW 3.3 lacks, and what stands in for each where the library or platform cannot make
# it: a diagonal resize still reads as "this can be dragged" as a crosshair.
const POINTER_FALLBACKS = Dict{PointerShape,PointerShape}(
    ResizeNWSEPointer => CrosshairPointer,
    ResizeNESWPointer => CrosshairPointer,
    MovePointer => PointingHandPointer,
    NotAllowedPointer => ArrowPointer,
)

# The shape asked for this frame. The pointer is a property of the frame, not of a view: it starts
# every frame as the arrow and whichever view asked last wins, so a shape nobody asks for again
# goes away by itself — there is nothing to reset when a view disappears.
const REQUESTED_POINTER = Ref(ArrowPointer)
const APPLIED_POINTER = Ref(ArrowPointer)
const STANDARD_CURSORS = Dict{PointerShape,GLFW.Cursor}()

"""
    request_pointer!(shape::PointerShape)

Show `shape` as the pointer for this frame. Called from `detect_click`, which is where a view knows
where the pointer is and what pressing there would do; later requests win over earlier ones.
"""
request_pointer!(shape::PointerShape) = (REQUESTED_POINTER[] = shape; nothing)

"""The shape requested so far this frame."""
requested_pointer()::PointerShape = REQUESTED_POINTER[]

"""Start a frame with the arrow; called by the run loop before the frame's `detect_click` pass."""
begin_pointer_frame!() = (REQUESTED_POINTER[] = ArrowPointer; nothing)

function standard_cursor(shape::PointerShape)::GLFW.Cursor
    return get!(STANDARD_CURSORS, shape) do
        cursor = try
            GLFW.CreateStandardCursor(GLFW_POINTER_SHAPES[shape])
        catch
            GLFW.Cursor(C_NULL)
        end
        cursor.handle != C_NULL && return cursor
        fallback = get(POINTER_FALLBACKS, shape, ArrowPointer)
        fallback == shape ? cursor : standard_cursor(fallback)
    end
end

"""
Give `window` the shape the frame asked for. Only on a change: setting the cursor is a call into
the window system, and the answer is the same on nearly every frame.
"""
function apply_requested_pointer!(window::GLFW.Window)
    shape = REQUESTED_POINTER[]
    shape == APPLIED_POINTER[] && return nothing
    APPLIED_POINTER[] = shape
    if shape == ArrowPointer
        GLFW.SetCursor(window, nothing)  # The window system's own default pointer.
    else
        GLFW.SetCursor(window, standard_cursor(shape))
    end
    return nothing
end

"""Destroy the cursors made for this window; called when the window closes."""
function clear_pointer_shapes!()
    # A fallback shares its stand-in's cursor, so each handle is destroyed once.
    for handle in unique(cursor.handle for cursor in values(STANDARD_CURSORS))
        handle != C_NULL && GLFW.DestroyCursor(GLFW.Cursor(handle))
    end
    empty!(STANDARD_CURSORS)
    REQUESTED_POINTER[] = ArrowPointer
    APPLIED_POINTER[] = ArrowPointer
    return nothing
end
