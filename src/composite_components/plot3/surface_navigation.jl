# ── Moving the camera: orbit, pan, zoom, the way a CAD program does ─────────────
#
# Every `Plot3` — box, spherical, cylindrical — takes these gestures, from `surface_navigation`:
#
# | gesture                                  | does                                   |
# |------------------------------------------|----------------------------------------|
# | left drag, Shift + middle drag           | orbit, about the point under the press |
# | middle drag                              | pan                                    |
# | trackpad two fingers                     | pan                                    |
# | trackpad Shift + two fingers             | orbit                                  |
# | pinch, mouse wheel, Ctrl/Cmd + scroll    | zoom, about the point under the cursor |
# | double-click                             | fit: zoom 1, target back in the middle |
#
# Axes whose radius is a scale (`SphericalAxes`, `CylindricalAxes`) take Ctrl/Cmd + scroll and
# Ctrl/Cmd + Shift + scroll for their limits before this sees them (`radial_scale_gesture`, the
# gestures `PolarPlot` shares), so there the camera zooms with the wheel and a pinch; their
# double-click also hands the scale back to auto-scaling.
#
# The mouse bindings are a CAD program's (Fusion 360's, SolidCraft's), the same on every
# platform; the trackpad ones are its macOS ones. Off macOS a trackpad's two-finger scroll cannot
# be told from a wheel (`current_scroll_is_precise`), so there it zooms, as a wheel does.
#
# Pan and the zoom about the cursor move the camera's `target` (`Plot3State.target`, box space),
# which needs the scale and axes of the picture last drawn: each plot hands the projection it drew
# with to `remember_surface_projection!`, keyed by its state's `cache_id`, with the way to fit it
# again at another angle. An orbit pressed over something drawn turns about that point, read back
# from the depth the plot drew into its framebuffer (`surface_pick_point`).

"""
    surface_targeted(projection, target) -> SurfaceProjection

`projection` moved on screen so that `target` (box space) lands where the box's middle did.
"""
function surface_targeted(projection::SurfaceProjection, target::NTuple{3,Float32})::SurfaceProjection
    target == (0.0f0, 0.0f0, 0.0f0) && return projection
    along_right = target[1] * projection.right[1] + target[2] * projection.right[2] + target[3] * projection.right[3]
    along_up = target[1] * projection.up[1] + target[2] * projection.up[2] + target[3] * projection.up[3]
    return SurfaceProjection(projection.center_x - projection.scale * along_right,
        projection.center_y + projection.scale * along_up, projection.scale,
        projection.right, projection.up, projection.view,
        projection.x_range, projection.y_range, projection.z_range, projection.z_aspect, projection.area)
end

"""
What a plot last drew with: its projection, the corner of the plot it was drawn at (in the
projection's coordinates: zero inside its own framebuffer), and `refit(azimuth, elevation, zoom)`,
its fit at another angle — before the target is applied (`surface_targeted`).
"""
struct RememberedSurfaceView
    projection::SurfaceProjection
    origin_x::Float32
    origin_y::Float32
    refit::FunctionWrapper{SurfaceProjection,Tuple{Float32,Float32,Float32}}
end

const SURFACE_LAST_PROJECTIONS = Dict{UInt64,RememberedSurfaceView}()
const SURFACE_MAX_REMEMBERED_PROJECTIONS = 256

"""
Keep the projection a plot drew with for the gestures of the next frames (see
`RememberedSurfaceView`).
"""
function remember_surface_projection!(cache_id::UInt64, projection::SurfaceProjection,
    origin_x::Float32, origin_y::Float32, refit)
    if length(SURFACE_LAST_PROJECTIONS) >= SURFACE_MAX_REMEMBERED_PROJECTIONS &&
       !haskey(SURFACE_LAST_PROJECTIONS, cache_id)
        empty!(SURFACE_LAST_PROJECTIONS)
    end
    SURFACE_LAST_PROJECTIONS[cache_id] = RememberedSurfaceView(projection, origin_x, origin_y,
        FunctionWrapper{SurfaceProjection,Tuple{Float32,Float32,Float32}}(refit))
    return nothing
end

"""
What a plot last drew with, and where a cursor at `(cursor_x, cursor_y)` falls in its projection's
coordinates, for a plot whose top-left is at `(plot_x, plot_y)`. `nothing` before the first draw.
"""
function remembered_surface_projection(cache_id::UInt64, plot_x::Float32, plot_y::Float32,
    cursor_x::Float32, cursor_y::Float32)
    remembered = get(SURFACE_LAST_PROJECTIONS, cache_id, nothing)
    remembered === nothing && return nothing
    return (remembered, cursor_x - plot_x + remembered.origin_x, cursor_y - plot_y + remembered.origin_y)
end

"""
    surface_pick_point(cache_id, remembered, local_x, local_y) -> Union{Nothing,NTuple{3,Float32}}

The point (box space) drawn at `(local_x, local_y)` — points from the plot's top-left — read back
from the depth buffer of the plot's cache framebuffer, which `remembered` drew. `nothing` where
nothing opaque was drawn (the depth is the cleared far plane), off the GPU path, or without one.

The 3D shaders write `−dot(box, view) / PLOT3_DEPTH_RANGE` as normalized depth, so a window depth
`d` is `dot(box, view) = (1 − 2d) PLOT3_DEPTH_RANGE`; the other two components are the screen
position undone. What is translucent writes no depth, so it is picked through.
"""
function surface_pick_point(cache_id::UInt64, remembered::RememberedSurfaceView,
    local_x::Float32, local_y::Float32)::Union{Nothing,NTuple{3,Float32}}
    gl_active() || return nothing
    cache = get(_render_caches, cache_id, nothing)
    (cache === nothing || !cache.is_valid || cache.framebuffer === nothing ||
     cache.depth_texture === nothing) && return nothing
    scale_factor = render_scale()
    column = floor(Int32, local_x * scale_factor)
    row = cache.cache_height - 1 - floor(Int32, local_y * scale_factor)
    (0 <= column < cache.cache_width && 0 <= row < cache.cache_height) || return nothing

    depth = Ref{Float32}(1.0f0)
    push_framebuffer!(cache.framebuffer)
    try
        ModernGL.glReadPixels(column, row, 1, 1, ModernGL.GL_DEPTH_COMPONENT, ModernGL.GL_FLOAT, depth)
    finally
        pop_framebuffer!()
    end
    (isfinite(depth[]) && depth[] < 1.0f0) || return nothing

    projection = remembered.projection
    along_view = (1.0f0 - 2.0f0 * depth[]) * PLOT3_DEPTH_RANGE
    along_right = (local_x + remembered.origin_x - projection.center_x) / projection.scale
    along_up = -(local_y + remembered.origin_y - projection.center_y) / projection.scale
    return ntuple(axis -> along_right * projection.right[axis] + along_up * projection.up[axis] +
                          along_view * projection.view[axis], 3)
end

"""
    surface_pivot_target(fitted, pivot, screen_x, screen_y) -> target

The target that puts `pivot` (box space) at `(screen_x, screen_y)` under `fitted`, a projection
before its target is applied: what an orbit about a picked point sets each frame, so the point
stays under the cursor while the picture turns around it. The target lies in the pivot's plane
across the line of sight.
"""
function surface_pivot_target(fitted::SurfaceProjection, pivot::NTuple{3,Float32},
    screen_x::Float32, screen_y::Float32)::NTuple{3,Float32}
    a = (screen_x - fitted.center_x) / fitted.scale
    b = (fitted.center_y - screen_y) / fitted.scale
    return ntuple(axis -> pivot[axis] - a * fitted.right[axis] - b * fitted.up[axis], 3)
end

"""
    surface_pan(state, projection, right, down) -> Plot3State

The camera moved so the picture moves `right` and `down` screen points: the target moves the other
way in the plane of the screen, `projection.scale` points to the box unit.
"""
function surface_pan(state::Plot3State, projection::SurfaceProjection,
    right::Float32, down::Float32; from::NTuple{3,Float32}=state.target)::Plot3State
    a = -right / projection.scale
    b = down / projection.scale
    target = ntuple(axis -> from[axis] + a * projection.right[axis] + b * projection.up[axis], 3)
    return Plot3State(state; target=target)
end

"""
    surface_zoom_at(state, projection, factor, cursor_x, cursor_y) -> Plot3State

Zoom by a gesture's `factor` (what it multiplies the span by: below 1 zooms in — `scroll_zoom_factor`,
`pinch_zoom_factor`), keeping the point under the cursor where it is. `projection` is what `state`
drew with, the cursor in its coordinates.

The fitted picture keeps its middle at the middle of the area whatever the zoom, so a point `d`
points from it at scale `s` is `d/s` box units from the target in the screen plane; at the new scale
it should be as many points from it, so the target moves by `d (1/s − 1/s′)`.
"""
function surface_zoom_at(state::Plot3State, projection::SurfaceProjection, factor::Float32,
    cursor_x::Float32, cursor_y::Float32)::Plot3State
    zoom = clamp(state.zoom / factor, SURFACE_MIN_ZOOM, SURFACE_MAX_ZOOM)
    zoom == state.zoom && return state
    scale = projection.scale
    new_scale = scale * zoom / state.zoom
    area = projection.area
    from_middle_x = cursor_x - (area.x + area.width / 2.0f0)
    from_middle_y = cursor_y - (area.y + area.height / 2.0f0)
    shrink = 1.0f0 / scale - 1.0f0 / new_scale
    a = from_middle_x * shrink
    b = -from_middle_y * shrink
    target = ntuple(axis -> state.target[axis] + a * projection.right[axis] + b * projection.up[axis], 3)
    return Plot3State(state; zoom=zoom, target=target)
end

"""
    surface_scroll_rotation(state, right, down, width, height) -> Plot3State

Orbit by a trackpad's swipe of `right`, `down` points: the drag's rate and directions
(`surface_drag_rotation`), added to where the camera is.
"""
function surface_scroll_rotation(state::Plot3State, right::Float32, down::Float32,
    width::Float32, height::Float32)::Plot3State
    (width > 0.0f0 && height > 0.0f0) || return state
    azimuth = Float32(rem2pi(Float64(state.azimuth - SURFACE_DRAG_TURN * right / width), RoundNearest))
    elevation = clamp(state.elevation + SURFACE_DRAG_TURN * down / height,
        -SURFACE_MAX_ELEVATION, SURFACE_MAX_ELEVATION)
    return Plot3State(state; azimuth=azimuth, elevation=elevation)
end

"""
    fit_surface_view(state) -> Plot3State

Everything in the frame again: zoom 1 and the target back at the box's middle. The angle stays.
"""
fit_surface_view(state::Plot3State)::Plot3State =
    Plot3State(state; zoom=1.0f0, target=(0.0f0, 0.0f0, 0.0f0), drag_anchor=nothing)

"""
The named views of `surface_standard_view`, as (azimuth, elevation). `view` points from the box to
the camera, so `:front` (azimuth −90°) looks along +y with x to the right, and `:top` looks down
with x right and y up the screen. Straight up and down stop just short of the pole
(`SURFACE_MAX_ELEVATION`).
"""
const SURFACE_STANDARD_VIEWS = Dict{Symbol,Tuple{Float32,Float32}}(
    :front => (-Float32(π) / 2, 0.0f0),
    :back => (Float32(π) / 2, 0.0f0),
    :right => (0.0f0, 0.0f0),
    :left => (Float32(π), 0.0f0),
    :top => (-Float32(π) / 2, SURFACE_MAX_ELEVATION),
    :bottom => (-Float32(π) / 2, -SURFACE_MAX_ELEVATION),
    :iso => (-Float32(π) / 4, Float32(atan(1 / sqrt(2)))),
)

"""
    surface_standard_view(state, name) -> Plot3State

The camera turned to a named view (`:front`, `:back`, `:left`, `:right`, `:top`, `:bottom`,
`:iso`) and fitted (`fit_surface_view`).
"""
function surface_standard_view(state::Plot3State, name::Symbol)::Plot3State
    haskey(SURFACE_STANDARD_VIEWS, name) ||
        throw(ArgumentError("no standard view `$name`; there are $(sort(collect(keys(SURFACE_STANDARD_VIEWS))))"))
    azimuth, elevation = SURFACE_STANDARD_VIEWS[name]
    return fit_surface_view(Plot3State(state; azimuth=azimuth, elevation=elevation))
end

"""
    surface_navigation(state, mouse_state, x, y, width, height) -> Union{Nothing,Plot3State}

The camera this frame's input moves `state` to (the table at the top of this file), or `nothing`
when it does not concern the camera. A drag counts when it began inside the plot, and keeps going
outside it. The release is `surface_navigation_released`.
"""
function surface_navigation(state::Plot3State, mouse_state::InputState,
    x::Float32, y::Float32, width::Float32, height::Float32;
    pick::Function=surface_pick_point)::Union{Nothing,Plot3State}

    cursor_x = Float32(mouse_state.x)
    cursor_y = Float32(mouse_state.y)
    over_plot = hit_test(x, y, width, height, cursor_x, cursor_y)
    remembered = remembered_surface_projection(state.cache_id, x, y, cursor_x, cursor_y)
    modifiers = mouse_state.modifier_keys

    zoom_by(factor) = remembered === nothing ?
                      Plot3State(state; zoom=clamp(state.zoom / factor, SURFACE_MIN_ZOOM, SURFACE_MAX_ZOOM)) :
                      surface_zoom_at(state, remembered[1].projection, factor, remembered[2], remembered[3])

    if over_plot && is_pinching(mouse_state)
        return zoom_by(pinch_zoom_factor(mouse_state))
    end

    scrolled = mouse_state.scroll_x != 0.0f0 || mouse_state.scroll_y != 0.0f0
    if over_plot && scrolled
        if is_command_key(modifiers)
            mouse_state.scroll_y == 0.0f0 && return nothing
            return zoom_by(scroll_zoom_factor(mouse_state))
        elseif mouse_state.scroll_precise
            right = mouse_state.scroll_x * PRECISE_SCROLL_POINTS
            down = mouse_state.scroll_y * PRECISE_SCROLL_POINTS
            modifiers.shift && return surface_scroll_rotation(state, right, down, width, height)
            has_any_modifier(modifiers) && return nothing
            remembered === nothing && return nothing
            return surface_pan(state, remembered[1].projection, right, down)
        elseif !has_any_modifier(modifiers) && mouse_state.scroll_y != 0.0f0
            return zoom_by(scroll_zoom_factor(mouse_state))
        end
        return nothing
    end

    if over_plot && mouse_state.was_double_clicked[LeftButton]
        fitted = fit_surface_view(state)
        return fitted == state ? nothing : fitted
    end

    button = mouse_state.is_dragging[LeftButton] ? LeftButton :
             mouse_state.is_dragging[MiddleButton] ? MiddleButton : nothing
    button === nothing && return nothing
    drag_start = mouse_state.drag_start_position[button]
    drag_start === nothing && return nothing
    hit_test(x, y, width, height, Float32(drag_start[1]), Float32(drag_start[2])) || return nothing

    anchor = state.drag_anchor
    if anchor === nothing
        mode = button == MiddleButton && !modifiers.shift ? :pan : :orbit
        pivot = nothing
        pivot_screen = (0.0f0, 0.0f0)
        if mode === :orbit && remembered !== nothing
            # Turn about what is under the press, kept where it is on screen.
            local_x = Float32(drag_start[1]) - x
            local_y = Float32(drag_start[2]) - y
            pivot = pick(state.cache_id, remembered[1], local_x, local_y)
            pivot_screen = (local_x + remembered[1].origin_x, local_y + remembered[1].origin_y)
        end
        anchor = SurfaceDragAnchor(cursor_x, cursor_y, state.azimuth, state.elevation, mode, state.target,
            pivot, pivot_screen)
        anchored = Plot3State(state; drag_anchor=anchor)
    else
        anchored = state
    end

    moved = if anchor.mode === :pan
        remembered === nothing ? anchored :
        surface_pan(anchored, remembered[1].projection, cursor_x - anchor.cursor_x, cursor_y - anchor.cursor_y;
            from=anchor.target)
    else
        turned = surface_drag_rotation(anchored, cursor_x, cursor_y, width, height)
        if anchor.pivot === nothing || remembered === nothing
            turned
        else
            fitted = remembered[1].refit(turned.azimuth, turned.elevation, turned.zoom)
            Plot3State(turned; target=surface_pivot_target(fitted, anchor.pivot, anchor.pivot_screen...))
        end
    end
    # A press without motion, or a hand resting mid-drag, costs neither a state change nor a redraw.
    moved == state && return nothing
    return moved
end

"""
The camera with its drag anchor dropped when no drag is in progress any more, or `nothing` when
there is none to drop.
"""
function surface_navigation_released(state::Plot3State, mouse_state::InputState)::Union{Nothing,Plot3State}
    state.drag_anchor === nothing && return nothing
    (mouse_state.is_dragging[LeftButton] || mouse_state.is_dragging[MiddleButton]) && return nothing
    return end_surface_drag(state)
end
