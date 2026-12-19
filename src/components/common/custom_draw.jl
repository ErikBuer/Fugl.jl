"""
Where a custom draw draws ([`custom_draw`](@ref)):

- `x`, `y`, `width`, `height`: the rectangle in points, as laid out.
- `projection`: points to clip space, the matrix every Fugl draw in this place uses. A 2D shader
  can take it as it is.
- `pixels`: the same rectangle in the bound framebuffer's pixels, `(x, y, width, height)` with the
  origin at the bottom left, as `glViewport` and `glScissor` take it. Under a rotation it is the
  rotated rectangle's bounding box.
- `framebuffer`: the framebuffer bound, 0 for the window's (or a cache's, inside a cached view).
"""
struct CustomDrawArea
    x::Float32
    y::Float32
    width::Float32
    height::Float32
    projection::Mat4{Float32}
    pixels::NTuple{4,Int32}
    framebuffer::UInt32
end

"""
    custom_draw(draw, x, y, width, height, projection_matrix)

Draw with OpenGL directly: a shader of your own, a depth buffer, anything Fugl's primitives do not
do. Fugl first draws everything it has recorded (`flush_draws!`), so what `draw` draws lands on top
of what came before it; then calls `draw(area::CustomDrawArea)`; then puts back the GL state Fugl
draws with, whatever `draw` changed: framebuffer, viewport and scissor (as the state tracker has
them), blend rule, depth test and depth writes, face culling and colour mask, and leaves no program, vertex array or
texture bound.

On entry the framebuffer, viewport, scissor and blend rule are the ones Fugl set for this place.
Draw with GL inside `draw`, not with Fugl's primitives: those are recorded and would be drawn only
after `draw` returns, on top of it.

Only the GL backend draws it. A vector export (SVG, PDF) has no GPU and draws nothing here: a view
that must export checks `vector_output(current_backend())` and draws with Fugl's primitives there.
"""
custom_draw(draw, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}) =
    custom_draw(current_backend(), draw, x, y, width, height, projection_matrix)

custom_draw(::RenderBackend, draw, ::Float32, ::Float32, ::Float32, ::Float32, ::Mat4{Float32}) = nothing

function custom_draw(::GLBackend, draw, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32})
    flush_draws!()
    area = CustomDrawArea(x, y, width, height, projection_matrix,
        area_pixels(x, y, width, height, projection_matrix), get_current_framebuffer())
    try
        draw(area)
    finally
        restore_gl_after_custom_draw!()
    end
    return nothing
end

"""
The pixels a rectangle in points covers in the bound framebuffer: its corners through the
projection and the current viewport, the bounding box of the four.
"""
function area_pixels(x::Float32, y::Float32, width::Float32, height::Float32,
    projection::Mat4{Float32})::NTuple{4,Int32}
    vx, vy, vw, vh = get_current_viewport()
    function to_pixels(px::Float32, py::Float32)
        clip = projection * Vec4{Float32}(px, py, 0.0f0, 1.0f0)
        return (vx + (clip[1] / clip[4] + 1.0f0) * 0.5f0 * vw, vy + (clip[2] / clip[4] + 1.0f0) * 0.5f0 * vh)
    end
    corners = (to_pixels(x, y), to_pixels(x + width, y), to_pixels(x, y + height), to_pixels(x + width, y + height))
    left = minimum(first, corners)
    right = maximum(first, corners)
    bottom = minimum(last, corners)
    top = maximum(last, corners)
    x0 = round(Int32, left)
    y0 = round(Int32, bottom)
    return (x0, y0, round(Int32, right) - x0, round(Int32, top) - y0)
end

"""
Put back the GL state Fugl draws with after a custom draw changed whatever it liked.
"""
function restore_gl_after_custom_draw!()
    ModernGL.glBindFramebuffer(ModernGL.GL_FRAMEBUFFER, get_current_framebuffer())
    vx, vy, vw, vh = get_current_viewport()
    ModernGL.glViewport(vx, vy, vw, vh)
    scissor = get_current_scissor()
    if scissor === nothing
        ModernGL.glDisable(ModernGL.GL_SCISSOR_TEST)
    else
        ModernGL.glEnable(ModernGL.GL_SCISSOR_TEST)
        ModernGL.glScissor(scissor[1], scissor[2], scissor[3], scissor[4])
    end
    enable_alpha_blending!()
    ModernGL.glDisable(ModernGL.GL_DEPTH_TEST)
    # Writes back on: a clear does not touch the depth buffer while they are off, so a draw that
    # left them off had the next frame tested against this frame's depth.
    ModernGL.glDepthMask(ModernGL.GL_TRUE)
    ModernGL.glDisable(ModernGL.GL_CULL_FACE)
    ModernGL.glColorMask(ModernGL.GL_TRUE, ModernGL.GL_TRUE, ModernGL.GL_TRUE, ModernGL.GL_TRUE)
    ModernGL.glUseProgram(0)
    ModernGL.glBindVertexArray(0)
    ModernGL.glBindBuffer(ModernGL.GL_ARRAY_BUFFER, 0)
    ModernGL.glActiveTexture(ModernGL.GL_TEXTURE0)
    ModernGL.glBindTexture(ModernGL.GL_TEXTURE_2D, 0)
    return nothing
end
