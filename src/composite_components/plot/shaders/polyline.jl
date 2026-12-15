const polyline_vertex_shader = GL.vert"""
#version 330 core

// Per-vertex: the corner of the segment quad. x in {0,1} runs along the segment,
// y in {-1,1} runs across it. Six of these make the two triangles.
layout (location = 0) in vec2 corner;

// Per-instance (divisor 1): the segment's two endpoints, in DATA space. Both come from the
// same point buffer, bound at a one-point offset from each other, so point i and point i+1
// cost no duplicated storage.
layout (location = 1) in vec2 point_a;
layout (location = 2) in vec2 point_b;

// Per-instance (divisor 1): cumulative arc length along the polyline, in SCREEN units, at each
// endpoint. Only meaningful for patterned lines — see `polyline_progress` for why this is
// precomputed on the CPU rather than derived here, and why a solid line binds garbage to it.
layout (location = 3) in float progress_a;
layout (location = 4) in float progress_b;

uniform mat4 projection;

// Data space -> screen space, as an affine map: screen = data * data_scale + data_offset.
// data_scale.y is negative, because data y grows upward and screen y grows downward.
uniform vec2 data_scale;
uniform vec2 data_offset;

uniform float line_width;

// Screen units per unit of `progress_a`/`progress_b`. A plot stores its arc lengths already in
// screen units and passes 1. A caller whose transform is isotropic — the same scale on both
// axes — may store them in data units instead and pass that scale here, so its patterned
// buffers survive a zoom as well as a pan.
uniform float progress_scale;

out vec2 v_line_pos;          // x = distance along segment, y = signed distance from centre
flat out float v_line_length; // segment length in screen units
out float v_line_progress;    // arc length from the start of this polyline run

// True only for NaN: every ordered comparison against a NaN operand is false.
bool is_nan(float v) {
    return !(v <= 0.0 || v >= 0.0);
}

void main() {
    vec2 a = point_a * data_scale + data_offset;
    vec2 b = point_b * data_scale + data_offset;

    float half_width = line_width * 0.5;

    // A NaN endpoint marks a gap in the trace (missing data). Collapse all six vertices of this
    // instance onto one point so the quad has zero area and rasterizes nothing — the instance
    // still runs, but draws no fragments, which is how a gap survives without splitting the
    // point buffer into one draw call per run.
    //
    // Tested by comparison rather than with `isnan()`. NaN is unordered, so it is the only value
    // for which both `<=` and `>=` against zero are false; that identity holds under any
    // conforming comparison. `isnan()` is specified since GLSL 1.30 but is documented as
    // returning whatever the implementation likes when the driver is built assuming finite
    // math, and several are — this codebase already carries scars from GL behaviour that held
    // on one target and not another. The comparison form costs the same and does not depend on
    // an intrinsic the optimiser is allowed to fold away.
    bool gap = is_nan(a.x) || is_nan(a.y) || is_nan(b.x) || is_nan(b.y);

    vec2 delta = b - a;
    float len = length(delta);

    // Referencing progress_b keeps the attribute live; the driver is otherwise free to optimise
    // location 4 away, and a location that does not exist cannot be bound.
    float unused = progress_b * 0.0;

    if (gap || len == 0.0) {
        gl_Position = vec4(0.0, 0.0, 0.0, 1.0);
        v_line_pos = vec2(0.0, 0.0);
        v_line_length = 0.0;
        v_line_progress = 0.0;
        return;
    }

    v_line_length = len;

    vec2 dir = delta / len;
    vec2 perp = vec2(-dir.y, dir.x);

    // Extend half a width past both ends, so a cap has room to be drawn by the fragment shader.
    // Matches `push_capped_line_quads!`: corner.x * 2 - 1 is -1 at the start, +1 at the end.
    float along = corner.x * len + (corner.x * 2.0 - 1.0) * half_width;
    vec2 position = a + dir * along + perp * (corner.y * half_width);

    v_line_pos = vec2(along, corner.y * half_width);

    // `progress_a + along` rather than a mix of the two endpoint values: `along` already is the
    // screen distance from the segment start, and progress_b - progress_a is exactly len, so
    // inside the segment body the two agree. This form also stays correct across the half-width
    // cap extensions, where `along` runs outside [0, len].
    v_line_progress = progress_a * progress_scale + along + unused;

    gl_Position = projection * vec4(position, 0.0, 1.0);
}
"""

const polyline_fragment_shader = GL.frag"""
#version 330 core

in vec2 v_line_pos;
flat in float v_line_length;
in float v_line_progress;

uniform vec4 line_color;
uniform float line_width;
uniform float line_cap_type;   // 0.0 = butt, 1.0 = square, 2.0 = round
uniform float line_pattern;    // 0.0 = solid, 1.0 = dash, 2.0 = dot, 3.0 = dash-dot
uniform float anti_aliasing_width;

out vec4 FragColor;

// Byte-for-byte the pattern function from the base shader (`shaders.jl`), so a dashed trace looks
// the same whichever path drew it. Branchless weighting rather than an if-chain, and the phase
// is scaled by line width so a thicker line gets proportionally longer dashes.
float dash_pattern(float progress, float style, float width) {
    float pattern_scale = max(1.0, width * 0.5);
    float scaled_progress = progress / pattern_scale;

    float solid_pattern = 1.0;

    float dash_cycle = mod(scaled_progress, 12.0);
    float dash_value = float(dash_cycle < 8.0);

    float dot_cycle = mod(scaled_progress, 6.0);
    float dot_value = float(dot_cycle < 2.0);

    float dashdot_cycle = mod(scaled_progress, 16.0);
    float dashdot_value = float(dashdot_cycle < 8.0) * float(dashdot_cycle >= 0.0) +
                          float(dashdot_cycle >= 10.0) * float(dashdot_cycle < 12.0);

    float solid_weight = float(abs(style - 0.0) < 0.1);
    float dash_weight = float(abs(style - 1.0) < 0.1);
    float dot_weight = float(abs(style - 2.0) < 0.1);
    float dashdot_weight = float(abs(style - 3.0) < 0.1);

    return solid_pattern * solid_weight +
           dash_value * dash_weight +
           dot_value * dot_weight +
           dashdot_value * dashdot_weight +
           solid_pattern * (1.0 - solid_weight - dash_weight - dot_weight - dashdot_weight);
}

void main() {
    float half_width = line_width * 0.5;
    float aa_width = max(0.001, anti_aliasing_width / line_width);

    float line_dist = v_line_pos.x;        // distance from the segment start
    float perp_dist = abs(v_line_pos.y);   // distance from the centre line

    // Same signed-distance construction as the base shader's capped line (`QUAD_MODE_CAPPED_LINE`), so a trace drawn through
    // this path is pixel-comparable with one drawn through the batched path.
    float sdf;
    if (line_cap_type < 0.5) {
        // BUTT — cut off flush at both ends
        sdf = max(max(-line_dist, line_dist - v_line_length), perp_dist - half_width);
    } else if (line_cap_type < 1.5) {
        // SQUARE — extended by half a width at both ends
        sdf = max(max(-line_dist - half_width, line_dist - v_line_length - half_width), perp_dist - half_width);
    } else {
        // ROUND — circular ends
        float body_sdf = max(max(-line_dist, line_dist - v_line_length), perp_dist - half_width);
        if (line_dist < 0.0) {
            sdf = min(length(vec2(line_dist, v_line_pos.y)) - half_width, body_sdf);
        } else if (line_dist > v_line_length) {
            sdf = min(length(vec2(line_dist - v_line_length, v_line_pos.y)) - half_width, body_sdf);
        } else {
            sdf = perp_dist - half_width;
        }
    }

    // The pattern applies across the whole quad, cap extensions included.
    //
    // The base shader's capped line restricts it to `line_dist` within [0, length] instead, which
    // is wrong for anything but an isolated segment and is why dashed *traces* have never
    // actually rendered dashed. Every segment's quad is extended half a width past both ends to
    // leave room for caps; on a dense polyline — a 400-point trace across 800 px has 2 px
    // segments and 1.5 px extensions — those extensions blanket the neighbouring segments. A
    // fragment sitting in a dash gap is then also covered by the next segment's extension, which
    // that test exempts from the pattern and so paints at full alpha. The gaps fill in and the
    // line comes out solid. It only looked correct on grid lines, whose single segment spans the
    // whole axis and whose extensions are a rounding error by comparison.
    //
    // `v_line_progress` is continuous through the extensions (it is `progress_a + along`, and
    // `along` runs past both ends), so evaluating the pattern there is well defined and agrees
    // with whatever the neighbouring segment computes for the same fragment.
    float pattern_alpha = line_pattern > 0.5
        ? dash_pattern(v_line_progress, line_pattern, line_width)
        : 1.0;

    float edge_alpha = 1.0 - smoothstep(-aa_width, aa_width, sdf);
    FragColor = vec4(line_color.rgb, line_color.a * edge_alpha * pattern_alpha);
}
"""

const polyline_prog = Ref{GL.Program}()
