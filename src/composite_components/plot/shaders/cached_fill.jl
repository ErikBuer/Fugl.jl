const cached_fill_vertex_shader = GL.vert"""
#version 330 core
layout (location = 0) in vec2 position;   // data space

uniform mat4 projection;
uniform vec2 data_scale;
uniform vec2 data_offset;

void main() {
    gl_Position = projection * vec4(position * data_scale + data_offset, 0.0, 1.0);
}
"""

const cached_fill_fragment_shader = GL.frag"""
#version 330 core
uniform vec4 fill_color;
out vec4 FragColor;

void main() {
    FragColor = fill_color;
}
"""

const cached_fill_prog = Ref{GL.Program}()
