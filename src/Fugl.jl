module Fugl

using ModernGL # OpenGL dependencies
# GLFW.jl, moved into Fugl as `Fugl.GLFW` (`src/GLFW/`, upstream copyright in its License.md):
# windows, input and their callbacks, which are stored so that a trimmed program can call them.
include("GLFW/GLFW.jl")
using .GLFW
# FreeType.jl and FreeTypeAbstraction.jl merged into one submodule: `FreeType` the raw `FT_*`
# bindings, `FreeType.Abstraction` the font API (`src/FreeType/`, upstream copyrights in its License.md).
include("FreeType/FreeType.jl")
using .FreeType
using .FreeType.Abstraction
using GeometryBasics
using GeometryBasics: MMatrix
using IndirectArrays
export Vec4f, Vec4
using ColorTypes
using ColorTypes.FixedPointNumbers: N0f8
using Base64: base64encode
using Zlib_jll: libz
import FileIO
import LinearAlgebra
# Reading SVG documents into shapes and rasterizing them (`src/SVG/`), for `components/image/svg_picture.jl`.
include("SVG/SVG.jl")
import .SVG
# Parsing LaTeX mathematics and setting it in boxes (`src/Math/`), for `components/text/Formula.jl`.
include("Math/Math.jl")
import .Math

const OPENGL_LOCK = ReentrantLock()

# OpenGL objects on ModernGL: programs, uniforms, buffers, vertex arrays, textures (see the file).
include("gl/GL.jl")

include("callbacks.jl")
export Callback, VoidCallback, StateCallback, wrap_callback

include("render_backend.jl")

# File access that a slow or vanished disk cannot use to stop the process (see the file).
include("gcsafe_io.jl")

# Upating frames on changes
include("frame_pacing.jl")
export request_redraw!, request_redraw_after!, @spawn_redrawing, close_window!
export RenderBackend, GLBackend, NullBackend
export current_backend, with_backend, render_headless, reset_all_caches!
export vector_output
export begin_group, end_group, begin_clip, end_clip, begin_local_clip, with_local_clip
export affine_translate, affine_scale, affine_rotate, affine_compose, affine_apply, affine_inverse

include("matrices.jl")
include("gl_context_state.jl")
export push_scissor!, pop_scissor!, with_scissor_clip, without_scissor_clip
export snapshot_gl_state, restore_gl_state!
include("input_context.jl")
export push_input_clip!, pop_input_clip!, with_input_clip, current_input_clip, pointer_in_clip, hit_test
include("dpi_scaling.jl")
export fugl_to_pixels, fugl_to_pixels_x, fugl_to_pixels_y
export pixels_to_fugl, pixels_to_fugl_x, pixels_to_fugl_y
export get_dpi_scale, get_logical_size, get_pixel_size
export set_manual_scaling!, get_effective_scale, adjust_manual_scaling!, get_manual_scaling
export get_effective_window_size
export get_system_dpi_ratio, get_pixel_perfect_scale
export create_dpi_scaling_ref
include("interaction_state.jl")
export InteractionState
include("overlay_system.jl")
include("pointer_shape.jl")
export PointerShape, ArrowPointer, IBeamPointer, CrosshairPointer, PointingHandPointer
export ResizeEWPointer, ResizeNSPointer, ResizeNWSEPointer, ResizeNESWPointer, MovePointer, NotAllowedPointer
export request_pointer!, requested_pointer
export add_overlay_function, render_overlays, clear_overlays
include("shaders.jl")
export initialize_shaders, register_shader_initializer!

include("input_state.jl")
include("macos_gestures.jl")
include("zoom_gesture.jl")
include("radial_scale.jl")
export MouseButton, LeftButton, RightButton, MiddleButton
export InputState, mouse_position_callback, char_callback, KeyEvent, PRECISE_SCROLL_POINTS
export scroll_zoom_factor, pinch_zoom_factor, is_pinching
export RadialScaleGesture, radial_scale_gesture, radial_scale_zoom, RADIAL_MIN_SPAN_FRACTION
export ButtonState, IsPressed, IsReleased
export mouse_button_callback
export file_drop_callback
export ModifierKeys, is_command_key, has_any_modifier

include("components/common/size.jl")
export Size

include("abstract_view.jl")
export AbstractView, SizedView, interpret_view
include("any_view.jl")
export AnyView

include("render_scale.jl")
export content_scale, render_scale, with_content_scale
export push_content_scale!, pop_content_scale!
export scaled_projection, embed_scaled_view
export anti_aliasing_width_points, resolve_anti_aliasing_width, set_anti_aliasing_width!

include("components.jl")
export TextRasterMode, PIXEL_SNAPPED_TEXT, CONTINUOUS_TEXT
export text_raster_mode, with_text_raster_mode
export push_text_raster_mode!, pop_text_raster_mode!

# The SVG backend
include("backends/vector_common.jl")
include("backends/vector_text.jl")
include("backends/vector_image.jl")
include("backends/vector_font.jl")
include("backends/svg/svg_document.jl")
include("backends/svg/svg_shapes.jl")
include("backends/svg/svg_lines.jl")
include("backends/svg/svg_text.jl")
include("backends/svg/svg_plot.jl")
include("backends/svg/svg_export.jl")
export SVGBackend, SVGDocument, render_svg, save_svg, svg_string

include("backends/pdf/pdf_font_resource.jl")
include("backends/pdf/pdf_document.jl")
include("backends/pdf/pdf_font.jl")
include("backends/pdf/pdf_draw.jl")
include("backends/pdf/pdf_text.jl")
include("backends/pdf/pdf_image.jl")
include("backends/pdf/pdf_export.jl")
export PDFBackend, PDFDocument, PDFPage, render_pdf, save_pdf, pdf_bytes

# Which of the backends above is drawing
include("backends/current_backend.jl")

include("backends/raster_export.jl")
export render_png

include("test_utilitites.jl")
export screenshot, screenshot_backend

include("window_icon.jl")
export set_window_icon!

include("precompile.jl")


"""
    create_gl_window(title, width_points, height_points) -> GLFW.Window

`GLFW.Window` with a readable failure.

Two things make a window that will not open hard to diagnose, and this exists for both.

The first is that the message is *invisible*. `GLFW.GLFWError` carries its code as an `ErrorCode`
enum, and Julia's `showerror` has to `show` that enum — which goes through `Base.Enums.namemap`
and, in a REPL that loaded GLFW during the same call (VS Code's, notably), fails with "method too
new to be called from this world context". The result is a stack trace whose first line reads
`ERROR: GLFW.GLFWError(` and then stops, with the actual reason nowhere on screen. Re-raising as a
plain `ErrorException` built from `Int32(code)` and the description string never touches the enum.

The second is that the commonest cause has a specific remedy that the raw message does not hint
at. GLFW.jl asks for an OpenGL 3.3 core context by default; when the driver cannot give one, GLX
reports `VERSION_UNAVAILABLE` / "Failed to create context: BadValue", which says nothing about
OpenGL versions to a reader who does not already know.
"""
function create_gl_window(title::AbstractString, width_points::Integer, height_points::Integer)
    try
        return GLFW.Window(name=title, resolution=(width_points, height_points))
    catch exception
        exception isa GLFW.GLFWError || rethrow()

        # Neither field is interpolated through `show`: that is the world-age trap above.
        code = Int32(getfield(exception, :code))
        description = String(getfield(exception, :description))

        hint = if occursin("context", description) || occursin("version", lowercase(description))
            """

            This usually means no OpenGL 3.3 core context is available. Common causes:
              - a remote/forwarded X session (indirect GLX cannot provide 3.3 core)
              - a graphics driver that was updated but not yet reloaded (a reboot fixes it)
              - a container or VM with no GL driver — install Mesa
            Check what the driver offers with `glxinfo -B | grep -i version`."""
        else
            ""
        end

        error("Could not create an OpenGL window (GLFW error $(code)): $(description)$(hint)")
    end
end

"""
    run(ui_function::Function; title::String="Fugl", window_width_points::Integer=1920, window_height_points::Integer=1080, fps_overlay::Bool=false, dpi_scaling::Union{Ref{DPIScaling},Nothing}=nothing, frames_between_gc::Int=300, icon=nothing)

Run the main loop for the GUI application.
This function handles the rendering and event processing for the GUI.

# Arguments
- `ui_function::Function`: Function that returns an AbstractView for the UI
- `title::String="Fugl"`: Window title
- `window_width_points::Integer=1920`: Initial window width in logical points
- `window_height_points::Integer=1080`: Initial window height in logical points
- `fps_overlay::Bool=false`: Show frame count and FPS in upper right corner
- `dpi_scaling::Union{Ref{DPIScaling},Nothing}=nothing`: DPI scaling reference
- `frames_between_gc::Int=300`: Number of frames between garbage collection
- `idle_redraw_interval::Real=1.0`: Longest an idle window goes without drawing [s]. A frame is
  otherwise drawn only when something asks for one (see `frame_pacing.jl`), so this is the most a
  change that wakes nobody can be late by.
- `icon=nothing`: Window icon — an image path, a vector of paths for several sizes, or a loaded
  RGBA matrix. Ignored on macOS and Wayland, which take the icon from the application bundle
  instead (see [`set_window_icon!`](@ref)).
"""
function run(ui_function::Function;
    title::String="Fugl",
    window_width_points::Integer=1920, window_height_points::Integer=1080,
    fps_overlay::Bool=false,
    dpi_scaling::Union{Ref{DPIScaling},Nothing}=nothing,
    frames_between_gc::Int=300,
    idle_redraw_interval::Real=1.0,
    icon=nothing
)
    # Draw with OpenGL for the lifetime of this loop, whatever a previous headless render left behind.
    CURRENT_BACKEND[] = GLBackend()

    # Initialize the GLFW window
    gl_window = create_gl_window(title, window_width_points, window_height_points)
    GL.begin_context!()
    GLFW.MakeContextCurrent(gl_window)

    enable_alpha_blending!()

    initialize_shaders()
    initialize_plot_shaders()
    initialize_gl_state!()

    set_window_icon!(gl_window, icon)

    # Load default font if not already loaded
    get_default_font()

    # Initialize local states
    mouse_state = InputState()

    # Store callbacks in local variables to prevent GC
    # Each also asks for the frames that show what the input changed.
    mouse_callback = (gl_window, button, action, mods) -> (mouse_button_callback(gl_window, button, action, mods, mouse_state); request_redraw!())
    mouse_pos_callback = (gl_window, xpos, ypos) -> (mouse_position_callback(gl_window, xpos, ypos, mouse_state); request_redraw!())
    key_callback_func = (gl_window, key, scancode, action, mods) -> (key_callback(gl_window, key, scancode, action, mods, mouse_state); request_redraw!())
    char_callback_func = (gl_window, codepoint) -> (char_callback(gl_window, codepoint, mouse_state); request_redraw!())
    scroll_callback_func = (gl_window, xoffset, yoffset) -> (scroll_callback(gl_window, xoffset, yoffset, mouse_state); request_redraw!())
    drop_callback_func = (gl_window, paths) -> (file_drop_callback(gl_window, paths, mouse_state); request_redraw!())

    GLFW.SetMouseButtonCallback(gl_window, mouse_callback)
    GLFW.SetCursorPosCallback(gl_window, mouse_pos_callback)
    GLFW.SetKeyCallback(gl_window, key_callback_func)
    GLFW.SetCharCallback(gl_window, char_callback_func)
    GLFW.SetScrollCallback(gl_window, scroll_callback_func)
    GLFW.SetDropCallback(gl_window, drop_callback_func)
    install_redraw_callbacks!(gl_window)
    install_macos_gestures!(mouse_state)

    # Initialize DPI scaling state
    # Create default DPI scaling if none provided 
    if dpi_scaling === nothing
        dpi_scaling = create_dpi_scaling_ref()
    end
    window_width_points, window_height_points = GLFW.GetWindowSize(gl_window)
    fb_width, fb_height = GLFW.GetFramebufferSize(gl_window)
    update_dpi_scaling!(dpi_scaling, window_width_points, window_height_points, fb_width, fb_height)

    # Use initial logical coordinate based projection matrix
    logical_projection_matrix = get_orthographic_matrix(0.0f0, Float32(dpi_scaling[].logical_width), Float32(dpi_scaling[].logical_height), 0.0f0, -1.0f0, 1.0f0)

    # Track frame count for GC management and debug overlay
    frame_count = 0
    last_ui = nothing  # Keep reference to prevent premature GC
    frames_owed = SETTLE_FRAMES  # Frames to draw before waiting for a reason to draw another
    idle_redraw_interval = Float64(idle_redraw_interval)

    # Debug overlay timing variables
    debug_frame_count = Ref(0)
    debug_last_time = Ref(time())
    debug_fps = Ref(0.0)  # Store current FPS as Ref for persistence
    debug_fps_update_interval = 0.5  # Update FPS every 0.5 seconds

    # Choose overlay function at compile time based on fps_overlay flag
    debug_overlay = fps_overlay ? render_fps_overlay : render_no_overlay

    # Choose debug stats update function at compile time based on fps_overlay flag
    update_debug_stats = fps_overlay ? update_fps_stats! : update_no_fps_stats

    CLOSE_REQUESTED[] = false  # A request left from before this window does not close it.
    set_wake_target_open!(true)
    try
        # Main loop
        while !window_should_close(gl_window)
            frame_start_time = time()
            frame_count += 1
            begin_render_cache_frame!()
            begin_redraw_requests!()

            # Update debug overlay stats using compile-time selected function
            current_fps_value = update_debug_stats(debug_frame_count, debug_last_time, frame_start_time, debug_fps_update_interval, debug_fps)

            # Update window size and DPI scaling
            window_width_points, window_height_points = GLFW.GetWindowSize(gl_window)
            fb_width_px, fb_height_px = GLFW.GetFramebufferSize(gl_window)

            # Update DPI scaling state
            update_dpi_scaling!(dpi_scaling, window_width_points, window_height_points, fb_width_px, fb_height_px)

            # Calculate our effective UI coordinate system (GLFW logical coordinates scaled by manual_scale)
            effective_width_points = Float32(window_width_points) / dpi_scaling[].manual_scale
            effective_height_points = Float32(window_height_points) / dpi_scaling[].manual_scale

            # Poll mouse position and convert from GLFW logical coordinates to our effective coordinate system
            mouse_x_logical, mouse_y_logical = Tuple(GLFW.GetCursorPos(gl_window))
            mouse_state.x = mouse_x_logical / dpi_scaling[].manual_scale  # Convert to effective coordinates
            mouse_state.y = mouse_y_logical / dpi_scaling[].manual_scale

            # Use full viewport - UI should always fill the entire window
            glViewport(0, 0, fb_width_px, fb_height_px)
            GL_STATE.current_viewport = (0, 0, Int32(fb_width_px), Int32(fb_height_px))

            # Projection matrix maps our effective coordinate space to fill entire window
            effective_projection_matrix = get_orthographic_matrix(0.0f0, effective_width_points, effective_height_points, 0.0f0, -1.0f0, 1.0f0)


            # Also keep pixel-based projection matrix for overlays and other actual pixel-based rendering
            pixel_projection_matrix = get_orthographic_matrix(0.0f0, Float32(fb_width_px), Float32(fb_height_px), 0.0f0, -1.0f0, 1.0f0)

            lock(OPENGL_LOCK) do
                # Clear the screen
                ModernGL.glClear(ModernGL.GL_COLOR_BUFFER_BIT)

                # What the garbage collector let go of since the last frame, on a frame boundary.
                GL.delete_released!()

                # IMPORTANT: Copy the input state immediately under lock protection
                # This prevents GLFW callbacks from modifying buffers while we're reading them
                locked_state = collect_state!(mouse_state)

                empty!(mouse_state.key_buffer)
                empty!(mouse_state.key_events)

                # Reset hit-test clip stack for this frame's detect_click pass
                reset_input_clip!()
                begin_pointer_frame!()

                # Generate the UI dynamically with error handling
                try
                    # Set current DPI scaling context for this rendering frame
                    set_current_dpi_scaling!(dpi_scaling)
                    ui::AbstractView = ui_function()
                    last_ui = ui  # Keep reference to prevent GC during this frame

                    # Use effective coordinates for UI layout - both click detection and rendering must use same coordinate system
                    click_result = detect_click(ui, locked_state, 0.0f0, 0.0f0, effective_width_points, effective_height_points, Int32(0))
                    if click_result !== nothing # Run captured action
                        click_result.action()
                    end

                    apply_requested_pointer!(gl_window)

                    interpret_view(ui, 0.0f0, 0.0f0, effective_width_points, effective_height_points, effective_projection_matrix, Point2f(Float32(mouse_state.x), Float32(mouse_state.y)), Size(effective_width_points, effective_height_points))

                    # Render overlays after main content
                    render_overlays()

                    # Framerate debug overlay (uses effective coordinates for consistent positioning)
                    # Render overlay using compile-time-selected function
                    debug_overlay(frame_count, current_fps_value, effective_width_points, effective_height_points, effective_projection_matrix)

                catch e
                    @error "Error generating UI" exception = (e, catch_backtrace())
                end

                # Draw what the frame recorded and has not drawn yet (`flat_batch.jl`).
                flush_draws!()

                # Reclaim the glyph atlas if this frame asked for more glyphs than fit. Must
                # happen here, between frames: repacking invalidates every UV, and the frame's
                # batches have only just been drawn.
                compact_glyph_atlas_if_needed!()

                # Free render caches no view has drawn from for a while. Here, between frames
                # and on the render thread, for the same reason as the atlas compaction above:
                # this deletes framebuffers and textures, and a delete landing mid-frame can
                # pull storage out from under draws already issued.
                evict_unused_render_caches!()
                evict_unused_polyline_buffers!()

                # Periodic GC management
                if frame_count % frames_between_gc == 0
                    GC.gc(false)
                end

                # Swap buffers and poll events
                GLFW.SwapBuffers(gl_window)
            end

            # Detect a frame that took too long (freeze detection). Timed from the frame's start to
            # its end, not between frames: the time a window spends waiting for a reason to draw is
            # not a slow frame.
            frame_duration = time() - frame_start_time
            if frame_duration > 5.0  # More than 5 seconds for a frame
                @warn "Slow frame detected: $(round(frame_duration, digits=2))s - possible freeze recovery"
                # Force garbage collection to free any leaked resources
                GC.gc(true)
                # Clear any accumulated input to prevent further overflow
                empty!(mouse_state.key_buffer)
                empty!(mouse_state.key_events)
            end

            # Let other Julia tasks on this thread run before the wait holds it in GLFW.
            yield()

            frames_owed = wait_for_next_frame(gl_window, frames_owed - 1, idle_redraw_interval)
        end
    finally
        # No wake may be posted to a window being destroyed.
        set_wake_target_open!(false)
        # Clean up - destroy window first to release OpenGL context
        clear_pointer_shapes!()
        GLFW.DestroyWindow(gl_window)
        clear_texture_cache!()
        clear_font_cache!()
        clear_glyph_atlas!()
        clear_text_batch!()
        clear_render_caches!()
        clear_polyline_buffers!()

        # Clear UI reference
        last_ui = nothing

        # Force final cleanup
        GC.gc()
    end
end

end