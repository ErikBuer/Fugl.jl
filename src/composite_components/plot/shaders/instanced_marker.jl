const instanced_marker_vertex_shader = GL.vert"""
#version 330 core

// Per-vertex: the shared corner quad. x in {0,1} across, y in {-1,1} up.
layout (location = 0) in vec2 corner;

// Per-instance (divisor 1): marker centre, in DATA space.
layout (location = 1) in vec2 center;

uniform mat4 projection;
uniform vec2 data_scale;
uniform vec2 data_offset;
uniform float marker_size;

out vec2 v_local_pos;   // position within the marker quad, -1..1 on both axes

// True only for NaN: every ordered comparison against a NaN operand is false. See the same
// helper in `polyline.jl` for why this is not `isnan()`.
bool is_nan(float v) {
    return !(v <= 0.0 || v >= 0.0);
}

void main() {
    // A missing sample has no marker. Collapse the quad rather than drawing one at a garbage
    // position — matches how the polyline shader handles a gap.
    if (is_nan(center.x) || is_nan(center.y)) {
        gl_Position = vec4(0.0, 0.0, 0.0, 1.0);
        v_local_pos = vec2(0.0, 0.0);
        return;
    }

    vec2 screen_center = center * data_scale + data_offset;
    vec2 local = vec2(corner.x * 2.0 - 1.0, corner.y);

    v_local_pos = local;
    gl_Position = projection * vec4(screen_center + local * marker_size, 0.0, 1.0);
}
"""

const instanced_marker_fragment_shader = GL.frag"""
#version 330 core

in vec2 v_local_pos;

uniform vec4 fill_color;
uniform vec4 border_color;
uniform float border_width;
uniform float marker_size;
uniform float marker_type;   // 0.0 = circle, 1.0 = triangle, 2.0 = rectangle, 3.0 = cross
uniform float anti_aliasing_width;

out vec4 FragColor;

float circle_sdf(vec2 p) {
    return length(p) - 1.0;
}

float rect_sdf(vec2 p) {
    vec2 d = abs(p) - vec2(1.0);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

float triangle_sdf(vec2 p) {
    const float k = sqrt(3.0);
    p.x = abs(p.x) - 1.0;
    p.y = p.y + 1.0/k;
    if (p.x + k*p.y > 0.0) p = vec2(p.x - k*p.y, -k*p.x - p.y)/2.0;
    p.x -= clamp(p.x, -2.0, 0.0);
    return -length(p)*sign(p.y);
}

// Distance function for a cross (×): two diagonal strokes `thickness` wide (local units), their round
// ends reaching the unit circle. Its whole silhouette is the border, so it is drawn in the border colour.
float cross_sdf(vec2 p, float thickness) {
    float reach = max(0.0, 1.0 - 0.5 * thickness) * 0.70710678;
    vec2 q = abs(p);   // one diagonal arm, by symmetry, from the centre to (reach, reach)
    vec2 arm = vec2(reach);
    float along = clamp(dot(q, arm) / dot(arm, arm), 0.0, 1.0);
    return length(q - arm * along) - 0.5 * thickness;
}

void main() {
    vec2 p = v_local_pos;
    float border_thickness = border_width / marker_size;

    // Same branchless blend of the shapes as `marker_fragment_shader`, so a marker drawn
    // through this path is pixel-comparable with one drawn through the batched path.
    float circle_dist = circle_sdf(p);
    float triangle_dist = triangle_sdf(p);
    float rect_dist = rect_sdf(p);
    float cross_dist = cross_sdf(p, border_thickness);

    float circle_weight = float(abs(marker_type - 0.0) < 0.1);
    float triangle_weight = float(abs(marker_type - 1.0) < 0.1);
    float rect_weight = float(abs(marker_type - 2.0) < 0.1);
    float cross_weight = float(abs(marker_type - 3.0) < 0.1);

    float dist = circle_dist * circle_weight +
                 triangle_dist * triangle_weight +
                 rect_dist * rect_weight +
                 cross_dist * cross_weight +
                 circle_dist * (1.0 - circle_weight - triangle_weight - rect_weight - cross_weight);

    float aa_width = max(0.001, anti_aliasing_width / marker_size);

    float outer_alpha = 1.0 - smoothstep(-aa_width, aa_width, dist);
    float inner_alpha = 1.0 - smoothstep(-aa_width, aa_width, dist + border_thickness);
    inner_alpha *= 1.0 - cross_weight;   // a cross has no inside: it is all border

    float border_alpha = outer_alpha * (1.0 - inner_alpha);
    float fill_alpha = inner_alpha;

    vec4 final_color = fill_color * fill_alpha + border_color * border_alpha;
    float total_alpha = max(fill_alpha, border_alpha);

    FragColor = vec4(final_color.rgb, final_color.a * total_alpha);
}
"""

const instanced_marker_prog = Ref{GL.Program}()
