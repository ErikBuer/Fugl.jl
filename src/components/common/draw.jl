draw_rectangle(::RenderBackend, ::Vector{Point2f}, ::Vec4{<:Float32}, ::Mat4{Float32}) = nothing

"""
    draw_rectangle(::GLBackend, vertices::Vector{Point2f}, color_rgba::Vec4{<:Float32}, projection_matrix::Mat4{Float32})

Draw a rectangle using the provided vertices and color.
"""
function draw_rectangle(::GLBackend, vertices::Vector{Point2f}, color_rgba::Vec4{<:Float32}, projection_matrix::Mat4{Float32})
    if length(vertices) == 4
        color = Vec4{Float32}(color_rgba)
        record_flat_quad!(vertices, (color, color, color, color), projection_matrix)
        return nothing
    end

    # Generate a uniform color array for all vertices
    colors = Vec{4,Float32}[color_rgba for _ in 1:4]

    # Define the elements (two triangles forming the rectangle)
    elements = NgonFace{3,UInt32}[
        (0, 1, 2),  # First triangle: bottom-left, bottom-right, top-right
        (2, 3, 0)   # Second triangle: top-right, top-left, bottom-left
    ]

    # Generate buffers for positions and colors
    buffers = GL.generate_buffers(prog[], position=vertices, color=colors)

    # Create a Vertex Array Object (VAO) with the primitive type GL_TRIANGLES
    vao = GL.VertexArray(buffers, elements)

    # Bind the shader program and VAO
    GL.bind(prog[])
    with_vao(vao) do
        GL.gluniform(prog[], :mode, QUAD_MODE_COLOR)
        GL.gluniform(prog[], :projection, projection_matrix)

        # Draw the rectangle using the VAO
        GL.draw(vao)

        # Unbind the VAO
    end
end

draw_gradient_rectangle(::RenderBackend, ::Vector{Point2f}, ::NTuple{4,Vec4{Float32}}, ::Mat4{Float32}) = nothing

"""
Draw a rectangle whose four corners each carry their own color, interpolated across the quad by
the rasterizer. `corner_colors` is `(top_left, bottom_left, bottom_right, top_right)`, matching
the vertex order `generate_rectangle_vertices` produces.

This is bilinear interpolation of the four corners, which is exactly what a saturation/value
color field is (white → hue horizontally, shaded to black vertically), so no dedicated gradient
shader is needed — the base program already takes a per-vertex color attribute. Alpha is
interpolated too, which is what makes a "transparent → opaque" overlay possible.
"""
function draw_gradient_rectangle(
    ::GLBackend,
    vertices::Vector{Point2f},
    corner_colors::NTuple{4,Vec4{Float32}},
    projection_matrix::Mat4{Float32}
)
    if length(vertices) == 4
        record_flat_quad!(vertices, corner_colors, projection_matrix)
        return nothing
    end

    colors = Vec{4,Float32}[corner_colors[1], corner_colors[2], corner_colors[3], corner_colors[4]]

    elements = NgonFace{3,UInt32}[
        (0, 1, 2),  # top-left, bottom-left, bottom-right
        (2, 3, 0)   # bottom-right, top-right, top-left
    ]

    buffers = GL.generate_buffers(prog[], position=vertices, color=colors)
    vao = GL.VertexArray(buffers, elements)

    GL.bind(prog[])
    with_vao(vao) do
        GL.gluniform(prog[], :mode, QUAD_MODE_COLOR)
        GL.gluniform(prog[], :projection, projection_matrix)

        GL.draw(vao)
    end
end

"""
    draw_rounded_gradient_rectangle(vertices, width, height, corner_colors, corner_radii,
        projection_matrix, anti_aliasing_width)

`draw_gradient_rectangle`'s four-corner gradient, cut to a rounded rectangle's edge: the corners
`corner_radii` (top-left, top-right, bottom-right, bottom-left) round off, anti-aliased, where a
plain gradient quad would stick out past a rounded border drawn over it. `corner_colors` are in
the vertices' order, `(top_left, bottom_left, bottom_right, top_right)`.

A backend that cannot cut a gradient draws the square one.
"""
draw_rounded_gradient_rectangle(
    vertices::Vector{Point2f},
    width::Float32,
    height::Float32,
    corner_colors::NTuple{4,Vec4{Float32}},
    corner_radii::Vec4{Float32},
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
) = draw_rounded_gradient_rectangle(current_backend(), vertices, width, height, corner_colors,
    corner_radii, projection_matrix, anti_aliasing_width)

draw_rounded_gradient_rectangle(
    backend::RenderBackend, vertices::Vector{Point2f}, ::Float32, ::Float32,
    corner_colors::NTuple{4,Vec4{Float32}}, ::Vec4{Float32}, projection_matrix::Mat4{Float32}, ::Float32
) = draw_gradient_rectangle(backend, vertices, corner_colors, projection_matrix)

function draw_rounded_gradient_rectangle(
    ::GLBackend,
    vertices::Vector{Point2f},
    width::Float32,
    height::Float32,
    corner_colors::NTuple{4,Vec4{Float32}},
    corner_radii::Vec4{Float32},
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
)
    length(vertices) == 4 || throw(ArgumentError("A rectangle has four corners, not $(length(vertices))."))
    # No border: the fill reaches the edge, rounded by the radii.
    shape = Vec4{Float32}(width, height, 0.0f0, resolve_anti_aliasing_width(anti_aliasing_width))
    record_rounded_rect!(vertices, corner_colors, Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 0.0f0), shape,
        corner_radii, projection_matrix)
    return nothing
end

"""
    draw_rounded_rectangle(
        vertices::Vector{Point2f},
        width::Float32, height::Float32,
        fill_color_rgba::Vec4{<:Float32}, border_color_rgba::Vec4{<:Float32},
        border_width::Float32, radius::Float32,
        projection_matrix::Mat4{Float32},
        anti_aliasing_width::Float32
    )

Draw a rounded rectangle with border, through the base program (`QUAD_MODE_ROUNDED_RECT`).
"""
draw_rounded_rectangle(
    vertices::Vector{Point2f},
    width::Float32,
    height::Float32,
    fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32},
    border_width::Float32,
    radius::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
) = draw_rounded_rectangle(
    current_backend(), vertices, width, height, fill_color_rgba, border_color_rgba,
    border_width, radius, projection_matrix, anti_aliasing_width
)

draw_rounded_rectangle(
    ::RenderBackend, ::Vector{Point2f}, ::Float32, ::Float32, ::Vec4{<:Float32},
    ::Vec4{<:Float32}, ::Float32, ::Float32, ::Mat4{Float32}, ::Float32
) = nothing

# Four equal radii: one path draws both kinds of rounded rectangle.
draw_rounded_rectangle(
    backend::GLBackend,
    vertices::Vector{Point2f},
    width::Float32,
    height::Float32,
    fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32},
    border_width::Float32,
    radius::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
) = draw_configurable_rectangle(backend, vertices, width, height, fill_color_rgba, border_color_rgba,
    border_width, Vec4{Float32}(radius, radius, radius, radius), projection_matrix, anti_aliasing_width)

"""
    draw_configurable_rectangle(
        vertices, width, height, fill_color, border_color, border_width,
        corner_radii, projection_matrix, anti_aliasing_width
    )

Draw a rectangle with configurable per-corner radii.

# Arguments
- `vertices`: Vector of corner positions
- `width`, `height`: Rectangle dimensions
- `fill_color`: Fill color as Vec4
- `border_color`: Border color as Vec4
- `border_width`: Border thickness in pixels
- `corner_radii`: Vec4 of corner radii (top-left, top-right, bottom-right, bottom-left)
- `projection_matrix`: Projection matrix
- `anti_aliasing_width`: Anti-aliasing width in pixels
"""
draw_configurable_rectangle(
    vertices::Vector{Point2f},
    width::Float32,
    height::Float32,
    fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32},
    border_width::Float32,
    corner_radii::Vec4{<:Float32},
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
) = draw_configurable_rectangle(
    current_backend(), vertices, width, height, fill_color_rgba, border_color_rgba,
    border_width, corner_radii, projection_matrix, anti_aliasing_width
)

draw_configurable_rectangle(
    ::RenderBackend, ::Vector{Point2f}, ::Float32, ::Float32, ::Vec4{<:Float32},
    ::Vec4{<:Float32}, ::Float32, ::Vec4{<:Float32}, ::Mat4{Float32}, ::Float32
) = nothing

function draw_configurable_rectangle(
    ::GLBackend,
    vertices::Vector{Point2f},
    width::Float32,
    height::Float32,
    fill_color_rgba::Vec4{<:Float32},
    border_color_rgba::Vec4{<:Float32},
    border_width::Float32,
    corner_radii::Vec4{<:Float32},
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
)

    length(vertices) == 4 || throw(ArgumentError("A rectangle has four corners, not $(length(vertices))."))
    shape = Vec4{Float32}(width, height, border_width, resolve_anti_aliasing_width(anti_aliasing_width))
    record_rounded_rect!(vertices, Vec4{Float32}(fill_color_rgba), Vec4{Float32}(border_color_rgba), shape,
        Vec4{Float32}(corner_radii), projection_matrix)
    return nothing
end
