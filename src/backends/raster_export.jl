"""
    render_png(ui_function; width, height)::Union{Vector{UInt8},Nothing}

Render one frame of `ui_function` into an offscreen buffer and return it as PNG bytes.

Returns `nothing` when there is no OpenGL context to render with — this is the raster counterpart
to [`render_svg`](@ref) and [`render_pdf`](@ref), and unlike them it cannot work without the GPU,
because rasterizing is exactly what the GPU is for here.

The image has an alpha channel and is cleared to transparent, so a drawing pasted into a document
does not arrive in a white box.

Must be called with the context current — from the render thread of a running app, or anywhere
`screenshot` would work. The framebuffer and viewport are pushed and popped around the render, and
the ambient DPI scaling is restored afterwards, so a frame in progress is left as it was found.
"""
function render_png(ui_function::Function; width::Int, height::Int)::Union{Vector{UInt8},Nothing}
    gl_active() || return nothing
    # The GL backend is the default even in a process with no window, so ask for a context too: a
    # GL call without one does nothing on Mesa and segfaults on macOS.
    GLFW.GetCurrentContext().handle == C_NULL && return nothing
    (width >= 1 && height >= 1) || return nothing

    saved_dpi_scaling = CURRENT_DPI_SCALING[]

    # The clear colour is global GL state that nothing here owns: the frame loop calls `glClear`
    # without setting it, taking whatever a component last left behind. Changing it and walking
    # away would repaint the window's background from then on.
    saved_clear_color = Vector{Float32}(undef, 4)
    ModernGL.glGetFloatv(ModernGL.GL_COLOR_CLEAR_VALUE, saved_clear_color)

    framebuffer, texture = create_rgba_framebuffer(width, height)
    framebuffer == 0 && return nothing

    pixels = Vector{UInt8}(undef, 4 * width * height)

    try
        push_framebuffer!(framebuffer)
        push_viewport!(Int32(0), Int32(0), Int32(width), Int32(height))
        try
            ModernGL.glClearColor(0.0f0, 0.0f0, 0.0f0, 0.0f0)
            ModernGL.glClear(ModernGL.GL_COLOR_BUFFER_BIT)

            dpi_scaling = create_dpi_scaling_ref()
            update_dpi_scaling!(dpi_scaling, width, height, width, height)
            set_current_dpi_scaling!(dpi_scaling)

            projection_matrix = get_orthographic_matrix(0.0f0, Float32(width), Float32(height), 0.0f0, -1.0f0, 1.0f0)

            root_view::AbstractView = ui_function()
            interpret_view(root_view, 0.0f0, 0.0f0, Float32(width), Float32(height),
                projection_matrix, Point2f(-1.0f0, -1.0f0), Size(Float32(width), Float32(height)))
            flush_draws!()

            ModernGL.glReadPixels(0, 0, width, height, ModernGL.GL_RGBA,
                ModernGL.GL_UNSIGNED_BYTE, pixels)
            unpremultiply_rgba!(pixels)
        finally
            pop_viewport!()
            pop_framebuffer!()
        end
    finally
        ModernGL.glDeleteFramebuffers(1, Ref(framebuffer))
        ModernGL.glDeleteTextures(1, Ref(texture))
        CURRENT_DPI_SCALING[] = saved_dpi_scaling
        ModernGL.glClearColor(saved_clear_color[1], saved_clear_color[2],
            saved_clear_color[3], saved_clear_color[4])
    end

    return encode_rgba_png(pixels, width, height)
end

"""
    unpremultiply_rgba!(pixels)

Turn tightly packed RGBA bytes read from a Fugl render target, which holds premultiplied colour
(see `enable_alpha_blending!`), into the straight colour a PNG stores.
"""
function unpremultiply_rgba!(pixels::Vector{UInt8})
    for offset in 0:4:length(pixels)-4
        alpha = pixels[offset+4]
        (alpha == 0x00 || alpha == 0xff) && continue
        for channel in 1:3
            value = round(Int, Int(pixels[offset+channel]) * 255 / Int(alpha))
            pixels[offset+channel] = UInt8(min(value, 255))
        end
    end
    return pixels
end

"""
    create_rgba_framebuffer(width, height)

An offscreen framebuffer with an alpha channel, or `(0, 0)` if it could not be completed.

`create_offscreen_framebuffer` exists alongside this one but is `GL_RGB`: a screenshot is opaque by
definition, while an image bound for the clipboard needs to say which parts of it are not there.
"""
function create_rgba_framebuffer(width::Int, height::Int)::Tuple{UInt32,UInt32}
    framebuffer = Ref{UInt32}(0)
    ModernGL.glGenFramebuffers(1, framebuffer)
    push_framebuffer!(framebuffer[])

    texture = Ref{UInt32}(0)
    try
        ModernGL.glGenTextures(1, texture)
        ModernGL.glBindTexture(ModernGL.GL_TEXTURE_2D, texture[])
        ModernGL.glTexImage2D(ModernGL.GL_TEXTURE_2D, 0, ModernGL.GL_RGBA, width, height, 0,
            ModernGL.GL_RGBA, ModernGL.GL_UNSIGNED_BYTE, C_NULL)
        ModernGL.glTexParameteri(ModernGL.GL_TEXTURE_2D, ModernGL.GL_TEXTURE_MIN_FILTER, ModernGL.GL_LINEAR)
        ModernGL.glTexParameteri(ModernGL.GL_TEXTURE_2D, ModernGL.GL_TEXTURE_MAG_FILTER, ModernGL.GL_LINEAR)
        ModernGL.glFramebufferTexture2D(ModernGL.GL_FRAMEBUFFER, ModernGL.GL_COLOR_ATTACHMENT0,
            ModernGL.GL_TEXTURE_2D, texture[], 0)

        if ModernGL.glCheckFramebufferStatus(ModernGL.GL_FRAMEBUFFER) != ModernGL.GL_FRAMEBUFFER_COMPLETE
            ModernGL.glDeleteTextures(1, texture)
            ModernGL.glDeleteFramebuffers(1, framebuffer)
            return (UInt32(0), UInt32(0))
        end
    finally
        pop_framebuffer!()
    end

    return (framebuffer[], texture[])
end

"""
    encode_rgba_png(pixels, width, height)

Encode tightly packed RGBA bytes as PNG.

OpenGL reads its rows from the bottom up, so they are reversed on the way into the image — the one
transformation between what the GPU hands back and what a picture is.
"""
function encode_rgba_png(pixels::Vector{UInt8}, width::Int, height::Int)::Union{Vector{UInt8},Nothing}
    image = Matrix{RGBA{N0f8}}(undef, height, width)
    for row in 1:height
        source_row = height - row + 1
        row_start = (source_row - 1) * width * 4
        for column in 1:width
            offset = row_start + (column - 1) * 4
            image[row, column] = RGBA{N0f8}(
                reinterpret(N0f8, pixels[offset+1]),
                reinterpret(N0f8, pixels[offset+2]),
                reinterpret(N0f8, pixels[offset+3]),
                reinterpret(N0f8, pixels[offset+4]))
        end
    end

    buffer = IOBuffer()
    try
        FileIO.save(FileIO.Stream{FileIO.format"PNG"}(buffer), image)
    catch exception
        @warn "Could not encode the rendered image as PNG" exception = exception
        return nothing
    end
    return take!(buffer)
end
