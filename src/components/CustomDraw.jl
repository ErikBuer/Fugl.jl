"""
A view that fills its space with drawing of its own, in OpenGL: see [`custom_draw`](@ref) for what
`draw` gets, may do and must not.
"""
struct CustomDrawView <: AbstractView
    draw::Callback{Nothing,Tuple{CustomDrawArea}}
end

"""
    CustomDraw(draw)

A view drawn by `draw(area::CustomDrawArea)` with OpenGL directly — a shader of its own, a depth
buffer — in whatever space it is given, like a `Plot` (wrap it in `FixedSize` or the like to size
it). It is drawn in order with the views around it: over what came before, under what comes after.
Nothing is drawn in an SVG or PDF export.

```julia
CustomDraw() do area
    x, y, w, h = area.pixels
    glEnable(GL_SCISSOR_TEST)
    glScissor(x, y, w, h)
    glClearColor(0.1f0, 0.2f0, 0.3f0, 1.0f0)
    glClear(GL_COLOR_BUFFER_BIT)
end
```
"""
function CustomDraw(draw::F)::CustomDrawView where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return CustomDrawView(wrap_callback(Callback{Nothing,Tuple{CustomDrawArea}}, draw))
end

function interpret_view(view::CustomDrawView, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    custom_draw(view.draw, x, y, width, height, projection_matrix)
    return nothing
end
