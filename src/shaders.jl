const vertex_shader = GL.vert"""
#version 330 core
layout(location = 0) in vec2 position; // Position in pixels
layout(location = 1) in vec4 color;    // A rounded rectangle's fill
layout(location = 2) in vec2 texcoord; // A rounded rectangle's [0,1] box coordinate
layout(location = 3) in float kind;    // 1 + a QUAD_MODE; 0 (the attribute not given) takes `mode`
layout(location = 4) in float shape;   // A rounded rectangle's first texel in `shape_data`

out vec4 v_color;
out vec2 v_texcoord;
flat out int v_kind;
flat out int v_shape;

uniform mat4 projection; // Projection matrix
uniform int mode;

void main() {
    // Transform position from pixels to NDC using the projection matrix
    gl_Position = projection * vec4(position, 0.0, 1.0);

    v_color = color;
    v_texcoord = texcoord;
    v_kind = kind > 0.5 ? int(kind + 0.5) - 1 : mode;
    v_shape = int(shape + 0.5);
}
"""

# Everything flat that Fugl draws, told apart per vertex by its kind (`QUAD_MODE_COLOR`,
# `QUAD_MODE_TEXTURE`, `QUAD_MODE_GLYPH`, `QUAD_MODE_ROUNDED_RECT`), so that quads of every kind can
# share a buffer and a draw (`flat_batch.jl`). A caller's own buffers without the `kind` attribute
# set the `mode` uniform instead. Text takes its colour from the vertices, like everything else
# here. A rounded rectangle's fill is its vertices' colour; the rest of it — border colour, shape
# (width, height, border width, anti-aliasing width) and corner radii — is three texels of
# `shape_data` from its `shape` on, so the vertex stays small for the glyphs that are most quads.
const fragment_shader = GL.frag"""
#version 330 core
in vec4 v_color;
in vec2 v_texcoord;
flat in int v_kind;
flat in int v_shape;

out vec4 FragColor;

uniform sampler2D image;
uniform samplerBuffer shape_data;

float dash_pattern(float progress, float style, float line_width) {
    // Scale pattern based on line width for consistent appearance
    float pattern_scale = max(1.0, line_width * 0.5);
    float scaled_progress = progress / pattern_scale;
    
    // Calculate all pattern types (branchless)
    float solid_pattern = 1.0;
    
    // Dash pattern: on for 8 units, off for 4 units
    float dash_cycle = mod(scaled_progress, 12.0);
    float dash_pattern = float(dash_cycle < 8.0);
    
    // Dot pattern: on for 2 units, off for 4 units  
    float dot_cycle = mod(scaled_progress, 6.0);
    float dot_pattern = float(dot_cycle < 2.0);
    
    // Dash-dot pattern: dash(8), gap(2), dot(2), gap(4)
    float dashdot_cycle = mod(scaled_progress, 16.0);
    float dashdot_pattern = float(dashdot_cycle < 8.0) * float(dashdot_cycle >= 0.0) +  // dash
                           float(dashdot_cycle >= 10.0) * float(dashdot_cycle < 12.0);  // dot
    
    // Create weights for each style (exactly one will be 1.0, others 0.0)
    // Use abs() to ensure floating point comparison works properly
    float solid_weight = float(abs(style - 0.0) < 0.1);
    float dash_weight = float(abs(style - 1.0) < 0.1);
    float dot_weight = float(abs(style - 2.0) < 0.1);
    float dashdot_weight = float(abs(style - 3.0) < 0.1);
    
    // Blend patterns using weights (branchless selection)
    return solid_pattern * solid_weight +
           dash_pattern * dash_weight +
           dot_pattern * dot_weight +
           dashdot_pattern * dashdot_weight +
           solid_pattern * (1.0 - solid_weight - dash_weight - dot_weight - dashdot_weight); // fallback to solid
}

// Signed distance to a rounded rectangle with per-corner radii, `p` its [0,1] box coordinate.
float sdRoundBox(vec2 p, vec4 radii, vec2 rect_size) {
    vec2 centered = (p - 0.5) * rect_size;
    vec2 half_size = 0.5 * rect_size;

    // radii = (top-left, top-right, bottom-right, bottom-left), chosen by quadrant
    float r = radii.x;
    if (centered.x > 0.0 && centered.y > 0.0) {
        r = radii.y;
    } else if (centered.x > 0.0 && centered.y < 0.0) {
        r = radii.z;
    } else if (centered.x < 0.0 && centered.y < 0.0) {
        r = radii.w;
    }

    vec2 q = abs(centered) - half_size + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void main() {
    if (v_kind == 1) {
        FragColor = texture(image, v_texcoord);
    } else if (v_kind == 2) {
        // A glyph atlas holds coverage in its red channel.
        FragColor = vec4(v_color.rgb, texture(image, v_texcoord).r * v_color.a);
    } else if (v_kind == 3) {
        vec4 border_color = texelFetch(shape_data, v_shape);
        vec4 rect_shape = texelFetch(shape_data, v_shape + 1);
        vec4 corner_radii = texelFetch(shape_data, v_shape + 2);
        float bw = rect_shape.z;
        float antialias = rect_shape.w;
        // The outer edge is the rectangle with its radii grown by the border width.
        float dist = sdRoundBox(v_texcoord, corner_radii + bw, rect_shape.xy);
        // Border: the band between dist = 0 (outer edge) and dist = -bw (inner edge)
        float border_alpha = smoothstep(-antialias, antialias, dist + bw) - smoothstep(-antialias, antialias, dist);
        // Fill: everything inside the border
        float fill_alpha = 1.0 - smoothstep(-antialias, antialias, dist + bw);
        FragColor = border_color * border_alpha + v_color * fill_alpha;
    } else if (v_kind == 4) {
        // A segment of a UI line (`draw_line`): x the distance along the line, y the side, -1 to 1.
        // Its texel: width, pattern, anti-aliasing width.
        vec4 line = texelFetch(shape_data, v_shape);
        float aa_width = max(0.001, line.z / line.x);
        float edge_alpha = 1.0 - smoothstep(1.0 - aa_width, 1.0, abs(v_texcoord.y));
        float pattern_alpha = dash_pattern(v_texcoord.x, line.y, line.x);
        FragColor = vec4(v_color.rgb, v_color.a * edge_alpha * pattern_alpha);
    } else if (v_kind == 5) {
        // A segment of a plot line (`LineBatch`), its quad extended by half a width at both ends:
        // x the distance from the segment's start, y from its centre line. Its texels: width,
        // pattern, cap, anti-aliasing width; length, and the dash progress at start and end.
        vec4 line = texelFetch(shape_data, v_shape);
        vec4 segment = texelFetch(shape_data, v_shape + 1);
        float line_width = line.x;
        float cap = line.z;
        float line_length = segment.x;
        float half_width = line_width * 0.5;
        float aa_width = max(0.001, line.w / line_width);
        float line_dist = v_texcoord.x;
        float perp_dist = abs(v_texcoord.y);
        // The progress runs from start to end across the extended quad, as it was interpolated.
        float progress = segment.y + (segment.z - segment.y) * (line_dist + half_width) / (line_length + 2.0 * half_width);

        float sdf;
        if (abs(cap - 0.0) < 0.1) {
            // BUTT_CAP - cut off at line ends (no extension)
            sdf = max(max(-line_dist, line_dist - line_length), perp_dist - half_width);
        } else if (abs(cap - 1.0) < 0.1) {
            // SQUARE_CAP - extend by half_width on both ends
            sdf = max(max(-line_dist - half_width, line_dist - line_length - half_width), perp_dist - half_width);
        } else {
            // ROUND_CAP - circular ends
            float body_sdf = max(max(-line_dist, line_dist - line_length), perp_dist - half_width);
            if (line_dist < 0.0) {
                sdf = min(length(vec2(line_dist, v_texcoord.y)) - half_width, body_sdf);
            } else if (line_dist > line_length) {
                sdf = min(length(vec2(line_dist - line_length, v_texcoord.y)) - half_width, body_sdf);
            } else {
                sdf = perp_dist - half_width;
            }
        }

        // The pattern applies to the line's body only, not its caps.
        float pattern_alpha = 1.0;
        if (line_dist >= 0.0 && line_dist <= line_length) {
            pattern_alpha = dash_pattern(progress, line.y, line_width);
        }
        float edge_alpha = 1.0 - smoothstep(-aa_width, aa_width, sdf);
        FragColor = vec4(v_color.rgb, v_color.a * edge_alpha * pattern_alpha);
    } else {
        FragColor = v_color;
    }
}
"""

# Global variable for the shader program
const prog = Ref{GL.Program}()

# What the base program (`prog`) draws, per vertex (`kind`, one more than these) or by its `mode`
# uniform: the vertices' colour, a picture's texels, a glyph atlas's coverage in the vertices'
# colour, a rounded rectangle with a border, a UI line's segment, or a plot line's segment with caps.
const QUAD_MODE_COLOR = Int32(0)
const QUAD_MODE_TEXTURE = Int32(1)
const QUAD_MODE_GLYPH = Int32(2)
const QUAD_MODE_ROUNDED_RECT = Int32(3)
const QUAD_MODE_LINE = Int32(4)
const QUAD_MODE_CAPPED_LINE = Int32(5)

# External shader registration system
# `VoidCallback`s, so calling one is not a dynamic call. Each is built when it is registered, in
# the registering package's `__init__`: one built while precompiling would lose its pointer.
const EXTERNAL_SHADER_INITIALIZERS = VoidCallback[]

"""
    register_shader_initializer!(init_function::Function)

Register an external shader initialization function to be called during Fugl's shader initialization.
This allows external packages (like FuglDrawing.jl) to register their shaders.

# Arguments
- `init_function::Function`: A function that will be called during shader initialization

# Example
```julia
# In FuglDrawing.jl
function initialize_drawing_shaders()
    # Initialize drawing-specific shaders
    drawing_prog[] = Program(drawing_vertex_shader, drawing_fragment_shader)
end

# Register with Fugl
Fugl.register_shader_initializer!(initialize_drawing_shaders)
```
"""
function register_shader_initializer!(init_function::F) where {F}  # `where`: specialized on what it wraps
    push!(EXTERNAL_SHADER_INITIALIZERS, VoidCallback(init_function))
end

"""
Initialize the shader program (must be called after OpenGL context is created)
"""
function initialize_shaders()
    # A new context: the streamed quads' buffers (`quad_stream.jl`) are made again on first use.
    reset_quad_streams!()
    prog[] = GL.Program(vertex_shader, fragment_shader)
    # Each sampler on its own unit from the start. Both default to unit 0, and a draw with a
    # `sampler2D` and a `samplerBuffer` on one unit is GL_INVALID_OPERATION on macOS — dropped. The
    # flat batch sets `shape_data` as it flushes shapes, but a draw through `prog[]` before that
    # (`draw_triangle_mesh` as the first thing in a fresh context, a screenshot of a SphericalPlot)
    # drew nothing at all.
    GL.bind(prog[])
    GL.gluniform(prog[], :image, Int32(0))
    GL.gluniform(prog[], :shape_data, Int32(1))
    reset_flat_batch!()

    # Initialize external shaders
    for init_function in EXTERNAL_SHADER_INITIALIZERS
        try
            init_function()
        catch e
            @warn "Failed to initialize external shader" exception = (e, catch_backtrace())
        end
    end
end