# Adding your own shaders

Fugl.jl provides a flexible system for external packages to register their own custom shaders. This allows you to create specialized rendering components while maintaining proper integration with Fugl's initialization system.

## Overview

External packages can register shader initialization functions that will be called automatically when Fugl initializes its OpenGL context. This ensures that your custom shaders are compiled and ready to use when your components need them.

## Basic Usage

### 1. Create your shader initialization function

```julia
using Fugl
using Fugl: GL

# Define your shaders
const my_vertex_shader = GL.vert"""
#version 330 core
layout(location = 0) in vec2 position;
layout(location = 1) in vec4 color;

out vec4 v_color;
uniform mat4 projection;

void main() {
    gl_Position = projection * vec4(position, 0.0, 1.0);
    v_color = color;
}
"""

const my_fragment_shader = GL.frag"""
#version 330 core
in vec4 v_color;
out vec4 FragColor;

void main() {
    FragColor = v_color;
}
"""

# Global references to store compiled programs
const my_program = Ref{GL.Program}()

# Initialization function
function initialize_my_shaders()
    my_program[] = GL.Program(my_vertex_shader, my_fragment_shader)
    @info "My custom shaders initialized successfully"
end
```

### 2. Register your initialization function

In your package's `__init__()` function:

```julia
function __init__()
    Fugl.register_shader_initializer!(initialize_my_shaders)
end
```

### 3. Draw with them through `custom_draw`

Fugl have starded doing batched drawing, with mostly a shared shader.
You can use your own, through `custom_draw`, or the
`CustomDraw` view that wraps it.

```julia
struct MyView <: Fugl.AbstractView end

function Fugl.interpret_view(view::MyView, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Fugl.Mat4{Float32}, cursor_position::Fugl.Point2f, window_size::Fugl.Size)
    custom_draw(x, y, width, height, projection_matrix) do area
        GL.bind(my_program[])
        GL.gluniform(my_program[], :projection, area.projection)
        # ... buffers and a draw call of your own
    end
end
```

`area` (a `CustomDrawArea`) has the rectangle in points (`x`, `y`, `width`, `height`), the
`projection` from points to clip space, and the same rectangle in the bound framebuffer's `pixels`
(`(x, y, width, height)` from the bottom left), which is what `glViewport` and `glScissor` take. A
3D view sets its own viewport and turns on its own depth test there: both are undone afterwards.

Draw with GL inside the callback, not with Fugl's own drawing functions: those are recorded and
appear only after the callback returns, on top of what it drew.

SVG and PDF export draw nothing for a custom draw, because they have no GPU. A view that has to
appear in an export checks `vector_output(current_backend())` and draws with Fugl's primitives
there instead.
