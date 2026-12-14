draw_closed_lines(::RenderBackend, ::Vector{Point2f}, ::Vec4{<:Float32}) = nothing

"""
    draw_closed_lines(::GLBackend, vertices::Vector{Point2f}, color_rgba::Vec4{<:Float32})

Draw closed lines using the provided vertices and color.
"""
function draw_closed_lines(::GLBackend, vertices::Vector{Point2f}, color_rgba::Vec4{<:Float32})
    # Generate a uniform color array for all vertices
    colors = Vec{4,Float32}[color_rgba for _ in 1:length(vertices)]

    # Generate buffers for positions and colors
    buffers = GL.generate_buffers(prog[], position=vertices, color=colors)

    # Create a Vertex Array Object (VAO) with the primitive type GL_LINE_LOOP
    vao = GL.VertexArray(buffers, GL_LINE_LOOP)

    # Bind the shader program and VAO
    GL.bind(prog[])
    with_vao(vao) do
        # Draw the vertices using the VAO
        GL.draw(vao)

        # Unbind the VAO
    end
end


draw_rectangle(::RenderBackend, ::Vector{Point2f}, ::Vec4{<:Float32}, ::Mat4{Float32}) = nothing

"""
    draw_rectangle(::GLBackend, vertices::Vector{Point2f}, color_rgba::Vec4{<:Float32}, projection_matrix::Mat4{Float32})

Draw a rectangle using the provided vertices and color.
"""
function draw_rectangle(::GLBackend, vertices::Vector{Point2f}, color_rgba::Vec4{<:Float32}, projection_matrix::Mat4{Float32})
    if length(vertices) == 4
        GL.bind(prog[])
        GL.gluniform(prog[], :mode, QUAD_MODE_COLOR)
        GL.gluniform(prog[], :projection, projection_matrix)
        color = Vec4{Float32}(color_rgba)
        stream_base_quad!(vertices, (color, color, color, color))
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
        GL.bind(prog[])
        GL.gluniform(prog[], :mode, QUAD_MODE_COLOR)
        GL.gluniform(prog[], :projection, projection_matrix)
        stream_base_quad!(vertices, corner_colors)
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
    draw_rounded_rectangle(
        vertices::Vector{Point2f},
        width::Float32, height::Float32,
        fill_color_rgba::Vec4{<:Float32}, border_color_rgba::Vec4{<:Float32},
        border_width::Float32, radius::Float32,
        projection_matrix::Mat4{Float32},
        anti_aliasing_width::Float32
    )

Draw a rounded rectangle with border using the custom shader.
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

# Four equal radii: one program draws both kinds of rounded rectangle.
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

    fill_color_f32 = Vec{4,Float32}(fill_color_rgba)
    border_color_f32 = Vec{4,Float32}(border_color_rgba)

    # UVs for [0,1] box, matching vertex order
    uvs = [
        Vec{2,Float32}(0, 1),  # Top-left
        Vec{2,Float32}(0, 0),  # Bottom-left
        Vec{2,Float32}(1, 0),  # Bottom-right
        Vec{2,Float32}(1, 1),  # Top-right
    ]
    elements = NgonFace{3,UInt32}[
        (0, 1, 2),
        (2, 3, 0)
    ]

    GL.bind(rounded_rect_prog[])
    GL.gluniform(rounded_rect_prog[], :projection, projection_matrix)
    GL.gluniform(rounded_rect_prog[], :fill_color, fill_color_f32)
    GL.gluniform(rounded_rect_prog[], :border_color, border_color_f32)
    GL.gluniform(rounded_rect_prog[], :border_width, border_width)
    GL.gluniform(rounded_rect_prog[], :corner_radii, corner_radii)
    GL.gluniform(rounded_rect_prog[], :aa, resolve_anti_aliasing_width(anti_aliasing_width))
    GL.gluniform(rounded_rect_prog[], :rect_size, Vec{2,Float32}(width, height))

    if length(vertices) == 4
        stream_uv_quad!(vertices)
        return nothing
    end

    buffers = GL.generate_buffers(rounded_rect_prog[], position=vertices, uv=uvs)
    vao = GL.VertexArray(buffers, elements)
    with_vao(vao) do
        GL.draw(vao)
    end
end
