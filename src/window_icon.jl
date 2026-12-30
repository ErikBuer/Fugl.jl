using ColorTypes: Colorant, RGBA

"""
    set_window_icon!(window::GLFW.Window, icon)

Set a window's icon. `icon` is a path to an image file, a vector of paths (several sizes, so the
window system can pick the closest one), an already-loaded RGBA matrix, or a vector of those.

Returns `true` if an icon was handed to GLFW, `false` if the platform ignores window icons or the
files could not be read.

# Platform support

GLFW implements this on X11 and Windows only. **On macOS and Wayland it is a documented no-op** —
those platforms take the icon from the application bundle (`.app`/`Info.plist` with an `.icns`) or
from a `.desktop` file, not from the running process. Shipping an icon there is a packaging
concern, not a code one, so this function reports `false` rather than pretending it worked.

# Example
```julia
Fugl.run(MyApp; icon="assets/icon.png")
```
"""
function set_window_icon!(window::GLFW.Window, icon_paths::AbstractVector{<:AbstractString})
    window_icons_supported() || return false

    images = Matrix{NTuple{4,UInt8}}[]
    for path in icon_paths
        if !isfile(path)
            log_warning("Window icon file not found: " * path)
            continue
        end
        try
            push!(images, load_window_icon(path))
        catch exception
            log_warning("Could not read window icon " * path, exception)
        end
    end

    isempty(images) && return false
    return set_window_icon!(window, images)
end

set_window_icon!(window::GLFW.Window, icon_path::AbstractString) = set_window_icon!(window, [icon_path])

function set_window_icon!(window::GLFW.Window, images::AbstractVector{<:AbstractMatrix{NTuple{4,UInt8}}})
    window_icons_supported() || return false

    GLFW.SetWindowIcon(window, collect(images))
    # GLFW only applies the icon while processing events.
    GLFW.PollEvents()
    return true
end

set_window_icon!(window::GLFW.Window, image::AbstractMatrix{<:Colorant}) =
    set_window_icon!(window, [to_icon_pixels(image)])

set_window_icon!(window::GLFW.Window, images::AbstractVector{<:AbstractMatrix{<:Colorant}}) =
    set_window_icon!(window, [to_icon_pixels(image) for image in images])

set_window_icon!(::GLFW.Window, ::Nothing) = false

"""
    window_icons_supported()::Bool

Whether the current GLFW platform applies per-window icons at all. False on macOS and Wayland.
"""
function window_icons_supported()::Bool
    platform = GLFW.GetPlatform()
    return platform != GLFW.PLATFORM_COCOA && platform != GLFW.PLATFORM_WAYLAND
end

"""
    load_window_icon(path)::Matrix{NTuple{4,UInt8}}

Read an image file into the RGBA byte layout `GLFW.SetWindowIcon` expects. GLFW's `cconvert`
transposes into row-major itself, so the matrix keeps Julia's `(height, width)` orientation.
"""
function load_window_icon(path::AbstractString)
    pixels = decode_image_file(path)
    pixels === nothing && throw(ArgumentError("not a PNG or JPEG picture: $path"))
    return to_icon_pixels(pixels)
end

to_icon_pixels(image::AbstractMatrix{<:Colorant}) =
    collect(reinterpret(NTuple{4,UInt8}, convert(Matrix{RGBA{N0f8}}, image)))
