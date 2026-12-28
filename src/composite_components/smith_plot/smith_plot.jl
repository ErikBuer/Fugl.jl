"""
Smith chart component for plotting reflection coefficient data.

The chart uses normalized impedance z = r + jx and maps it to reflection
coefficient Gamma via:
Gamma = (z - 1) / (z + 1)
"""

include("smith_style.jl")
include("smith_state.jl")

"""
One curve on a Smith chart, in Γ. `show_line` and `show_markers` say what is drawn — a line through
the points, a marker on each, or both; `line_style` is the line's pattern. A trace's markers are in
`marker_color`, or the chart style's marker colour when that is `nothing` — so several traces can be
told apart by their markers as well as their lines.
"""
struct SmithTrace
    gamma_re::Vector{Float32}
    gamma_im::Vector{Float32}
    label::String
    color::Vec4f
    width::Float32
    show_markers::Bool
    marker_size::Float32
    muted::Bool
    hovered::Bool
    show_line::Bool
    line_style::LinePattern
    marker_color::Union{Nothing,Vec4f}
end

function SmithTrace(
    gamma_re::Vector{<:Real},
    gamma_im::Vector{<:Real};
    label::String="",
    color::Vec4f=Vec4f(0.05f0, 0.45f0, 0.85f0, 1.0f0),
    width::Float32=2.2f0,
    show_markers::Bool=false,
    marker_size::Float32=4.5f0,
    muted::Bool=false,
    hovered::Bool=false,
    show_line::Bool=true,
    line_style::LinePattern=SOLID,
    marker_color::Union{Nothing,Vec4f}=nothing
)::SmithTrace
    return SmithTrace(
        Float32.(gamma_re),
        Float32.(gamma_im),
        label,
        color,
        width,
        show_markers,
        marker_size,
        muted,
        hovered,
        show_line,
        line_style,
        marker_color
    )
end

function SmithTrace(trace::SmithTrace;
    gamma_re=trace.gamma_re,
    gamma_im=trace.gamma_im,
    label=trace.label,
    color=trace.color,
    width=trace.width,
    show_markers=trace.show_markers,
    marker_size=trace.marker_size,
    muted=trace.muted,
    hovered=trace.hovered,
    show_line=trace.show_line,
    line_style=trace.line_style,
    marker_color=trace.marker_color
)::SmithTrace
    return SmithTrace(gamma_re, gamma_im, label, color, width, show_markers, marker_size, muted, hovered,
        show_line, line_style, marker_color)
end

"""
Create a Smith trace from normalized impedance points z = r + jx.
"""
function SmithTraceFromNormalizedImpedance(
    r_data::Vector{<:Real},
    x_data::Vector{<:Real};
    label::String="",
    color::Vec4f=Vec4f(0.05f0, 0.45f0, 0.85f0, 1.0f0),
    width::Float32=2.2f0,
    show_markers::Bool=false,
    marker_size::Float32=4.5f0,
    muted::Bool=false
)::SmithTrace
    n = min(length(r_data), length(x_data))
    gamma_re = Vector{Float32}(undef, n)
    gamma_im = Vector{Float32}(undef, n)

    for i in 1:n
        r = Float32(r_data[i])
        x = Float32(x_data[i])

        den_re = r + 1.0f0
        den_im = x
        den_mag2 = den_re * den_re + den_im * den_im

        if den_mag2 < 1f-12
            gamma_re[i] = NaN32
            gamma_im[i] = NaN32
            continue
        end

        num_re = r - 1.0f0
        num_im = x

        gamma_re[i] = (num_re * den_re + num_im * den_im) / den_mag2
        gamma_im[i] = (num_im * den_re - num_re * den_im) / den_mag2
    end

    return SmithTrace(gamma_re, gamma_im;
        label=label,
        color=color,
        width=width,
        show_markers=show_markers,
        marker_size=marker_size,
        muted=muted
    )
end

"""
Create a Smith trace from unnormalized impedance Z = R + jX using z0.
"""
function SmithTraceFromImpedance(
    r_data::Vector{<:Real},
    x_data::Vector{<:Real};
    z0::Real=50.0,
    label::String="",
    color::Vec4f=Vec4f(0.05f0, 0.45f0, 0.85f0, 1.0f0),
    width::Float32=2.2f0,
    show_markers::Bool=false,
    marker_size::Float32=4.5f0,
    muted::Bool=false
)::SmithTrace
    z0_f = Float32(z0)
    return SmithTraceFromNormalizedImpedance(
        Float32.(r_data) ./ z0_f,
        Float32.(x_data) ./ z0_f;
        label=label,
        color=color,
        width=width,
        show_markers=show_markers,
        marker_size=marker_size,
        muted=muted
    )
end

"""
Create a Smith trace from normalized admittance y = g + jb.
Converts y -> z = 1/y, then z -> Gamma.
"""
function SmithTraceFromNormalizedAdmittance(
    g_data::Vector{<:Real},
    b_data::Vector{<:Real};
    label::String="",
    color::Vec4f=Vec4f(0.85f0, 0.30f0, 0.10f0, 1.0f0),
    width::Float32=2.2f0,
    show_markers::Bool=false,
    marker_size::Float32=4.5f0,
    muted::Bool=false
)::SmithTrace
    n = min(length(g_data), length(b_data))
    r_data = Vector{Float32}(undef, n)
    x_data = Vector{Float32}(undef, n)

    for i in 1:n
        g = Float32(g_data[i])
        b = Float32(b_data[i])
        den = g * g + b * b
        if den < 1f-12
            r_data[i] = Inf32
            x_data[i] = 0.0f0
        else
            r_data[i] = g / den
            x_data[i] = -b / den
        end
    end

    return SmithTraceFromNormalizedImpedance(r_data, x_data;
        label=label,
        color=color,
        width=width,
        show_markers=show_markers,
        marker_size=marker_size,
        muted=muted
    )
end

struct SmithPlotView <: AbstractView
    traces::Vector{SmithTrace}
    style::SmithStyle
    state::SmithState
    on_state_change::StateCallback{SmithState}
end

function SmithPlot(
    traces::Vector{SmithTrace},
    style::SmithStyle=SmithStyle(),
    state::SmithState=SmithState(),
    on_state_change::F=(new_state) -> nothing
)::SmithPlotView where {F}  # `F`: an argument only passed on is compiled for `Function` otherwise
    return SmithPlotView(traces, style, state, wrap_callback(StateCallback{SmithState}, on_state_change))
end

function measure(view::SmithPlotView)::Tuple{Float32,Float32}
    return (Inf32, Inf32)
end

function apply_layout(view::SmithPlotView, x::Float32, y::Float32, width::Float32, height::Float32)
    return (x, y, width, height)
end

"""
    smith_chart_layout(state, style, x, y, width, height) -> (center_x, center_y, chart_radius) or nothing

Where Γ = 0 lands and how many points one unit of Γ spans, for a chart drawn into the rectangle —
the whole unit disc fitted to it at `zoom` 1, and `state`'s `center` Γ in the middle of it. One
definition for drawing and for the pointer, so a zoom about the cursor keeps what is under it there.
`nothing` when the rectangle is too small to draw into.
"""
function smith_chart_layout(state::SmithState, style::SmithStyle, x::Float32, y::Float32,
    width::Float32, height::Float32)::Union{Nothing,Tuple{Float32,Float32,Float32}}
    # Room outside the unit circle: half its outline, and half of the "0" and "inf" labels centred
    # on the ends of the real axis.
    room_x = room_y = style.outer_circle_width / 2.0f0
    if style.show_labels
        font = get_font(TextStyle(size_points=style.label_size_points))
        widest = max(measure_word_width_cached(font, "0", style.label_size_points),
            measure_word_width_cached(font, "inf", style.label_size_points))
        room_x = max(room_x, widest / 2.0f0)
    end
    inner_w = width - 2.0f0 * room_x
    inner_h = height - 2.0f0 * room_y
    (inner_w > 0 && inner_h > 0) || return nothing
    chart_radius = min(inner_w, inner_h) / 2.0f0 * state.zoom
    middle_x = x + width / 2.0f0
    middle_y = y + height / 2.0f0
    return (middle_x - state.center_re * chart_radius, middle_y + state.center_im * chart_radius, chart_radius)
end

"""The Γ under screen point `(px, py)` for a chart laid out as `smith_chart_layout` says."""
function smith_screen_to_gamma(layout::Tuple{Float32,Float32,Float32}, px::Float32, py::Float32)::Tuple{Float32,Float32}
    center_x, center_y, chart_radius = layout
    return ((px - center_x) / chart_radius, (center_y - py) / chart_radius)
end

"""
`state` with its centre moved so that Γ `gamma` sits under screen point `(px, py)` at `zoom` — the
one step both a zoom about the cursor and a pan are made of.
"""
function smith_state_with_gamma_at(state::SmithState, style::SmithStyle, x::Float32, y::Float32,
    width::Float32, height::Float32, gamma::Tuple{Float32,Float32}, px::Float32, py::Float32,
    zoom::Float32)::SmithState
    unzoomed = smith_chart_layout(SmithState(state; zoom=zoom, center_re=0.0f0, center_im=0.0f0),
        style, x, y, width, height)
    unzoomed === nothing && return state
    middle_x, middle_y, chart_radius = unzoomed
    return SmithState(state;
        zoom=zoom,
        center_re=gamma[1] - (px - middle_x) / chart_radius,
        center_im=gamma[2] + (py - middle_y) / chart_radius)
end

function detect_click(view::SmithPlotView, mouse_state::InputState, x::Float32, y::Float32,
    width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    z = Int32(parent_z + 1)
    mouse_x, mouse_y = Float32(mouse_state.x), Float32(mouse_state.y)
    inside = inside_component(view, x, y, width, height, mouse_x, mouse_y)

    # Ctrl/Cmd + scroll and a pinch zoom about the cursor, as `Plot` does.
    zooming_scroll = mouse_state.scroll_y != 0.0f0 && is_command_key(mouse_state.modifier_keys)
    if (zooming_scroll || is_pinching(mouse_state)) && inside
        layout = smith_chart_layout(view.state, view.style, x, y, width, height)
        layout === nothing && return nothing
        factor = is_pinching(mouse_state) ? pinch_zoom_factor(mouse_state) : scroll_zoom_factor(mouse_state)
        zoom = clamp(view.state.zoom / factor, SMITH_MIN_ZOOM, SMITH_MAX_ZOOM)
        gamma = smith_screen_to_gamma(layout, mouse_x, mouse_y)
        return ClickResult(z, () -> view.on_state_change(smith_state_with_gamma_at(
            view.state, view.style, x, y, width, height, gamma, mouse_x, mouse_y, zoom)))
    end

    if mouse_state.was_double_clicked[LeftButton] && inside && smith_view_is_zoomed(view.state)
        return ClickResult(z, () -> view.on_state_change(reset_smith_view(view.state)))
    end

    # A middle-button drag keeps the Γ it was pressed on under the pointer.
    if mouse_state.is_dragging[MiddleButton]
        start = mouse_state.drag_start_position[MiddleButton]
        start === nothing && return nothing
        start_x, start_y = Float32(start[1]), Float32(start[2])
        inside_component(view, x, y, width, height, start_x, start_y) || return nothing
        return ClickResult(z, () -> begin
            anchor = view.state.drag_anchor
            if anchor === nothing
                layout = smith_chart_layout(view.state, view.style, x, y, width, height)
                layout === nothing && return
                view.on_state_change(SmithState(view.state; drag_anchor=smith_screen_to_gamma(layout, start_x, start_y)))
            else
                view.on_state_change(smith_state_with_gamma_at(view.state, view.style, x, y, width, height,
                    anchor, mouse_x, mouse_y, view.state.zoom))
            end
        end)
    elseif view.state.drag_anchor !== nothing
        view.on_state_change(SmithState(view.state; drag_anchor=nothing))
    end

    return nothing
end

function _smith_data_to_screen(
    gamma_re::Float32,
    gamma_im::Float32,
    center_x::Float32,
    center_y::Float32,
    radius::Float32
)::Tuple{Float32,Float32}
    return (center_x + gamma_re * radius, center_y - gamma_im * radius)
end

# ── Drawing the chart's curves ────────────────────────────────────────────────
#
# Every line on a Smith chart — the rim, the constant-r and constant-x circles, the admittance
# circles, the data trace — is a chain of points in the Γ plane, so they all go through one path:
# tessellate in Γ, hand the Γ-space points to `draw_polyline`, and let the vertex shader map them
# onto the chart with the affine transform below.
#
# Two things follow from that, and both are the point of doing it this way.
#
# The geometry is *view-independent*. A grid circle's points are the same numbers whatever size the
# chart is drawn at, so they hash to the same key, live in one GPU buffer, and are reused by every
# Smith chart on the sheet and by every redraw of them — where the previous path re-expanded a few
# thousand screen-space points into triangle soup and re-uploaded it on each redraw.
#
# And the tessellation is chosen from how long the curve actually is *on screen*, which the older
# fixed segment count could not do. A fixed count over the whole circle is spent uniformly around
# it, while what is drawn is only the part inside the unit disc: the constant-reactance circles for
# small |x| have a radius of several Γ units and show a short arc of it, so they were getting a
# handful of segments across hundreds of points of screen — which is exactly what made those lines
# look like polygons. `_smith_visible_arc` finds the visible interval, and only that is sampled.

"""
Target spacing between the vertices a Smith curve is tessellated into, in layout points, plus the
bounds that spacing is clamped to.

Two points per segment is below what anti-aliasing can resolve, so the result reads as a curve
rather than as a chain; the ceiling is there so a degenerate radius cannot ask for an unbounded
buffer, and the floor keeps a very small chart from collapsing into a triangle.
"""
const SMITH_ARC_SEGMENT_POINTS = 2.0f0
const SMITH_ARC_MIN_SEGMENTS = 24
const SMITH_ARC_MAX_SEGMENTS = 4096

"""
The Γ plane's own extent — the unit disc's bounding box. What the polyline path is told the data
covers; the chart never shows anything outside it.
"""
const SMITH_GAMMA_BOUNDS = Rectangle(-1.0f0, -1.0f0, 2.0f0, 2.0f0)

"""
How close to the rim a point may sit, as a fraction of the unit radius. Points beyond it are pulled
back so a line's anti-aliased edge stays inside the outer circle rather than fringing across it.
"""
const SMITH_RIM_CLIP = 0.9985f0

"""
    _smith_transform(center_x, center_y, chart_radius) -> PlotTransform

Γ plane -> the chart's drawing area, as the affine map the polyline vertex shader applies:
`screen = Γ * scale + offset`. The y scale is negative because Γ's imaginary axis points up and
screen y points down — the same convention `PlotTransform` uses for every other plot.
"""
function _smith_transform(center_x::Float32, center_y::Float32, chart_radius::Float32)::PlotTransform
    return PlotTransform(
        Point2f(chart_radius, -chart_radius),
        Point2f(center_x, center_y),
        Rectangle(center_x - chart_radius, center_y - chart_radius, 2.0f0 * chart_radius, 2.0f0 * chart_radius)
    )
end

"""
    _smith_segments(gamma_radius, span, chart_radius) -> Int

How many segments an arc of `span` radians on a circle of radius `gamma_radius` (in Γ units) is
worth, given that the chart's unit radius is `chart_radius` points on screen.
"""
function _smith_segments(gamma_radius::Float32, span::Float32, chart_radius::Float32)::Int
    arc_points = abs(gamma_radius * span) * chart_radius
    return clamp(ceil(Int, arc_points / SMITH_ARC_SEGMENT_POINTS),
        SMITH_ARC_MIN_SEGMENTS, SMITH_ARC_MAX_SEGMENTS)
end

# TODO not verified
"""
    _smith_visible_arc(c_re, c_im, radius) -> (start_angle, span) or nothing

The interval of a circle in the Γ plane that lies inside the unit disc.

A point on the circle is `c + R·e^{it}`, and it is inside when `|c|² + R² + 2R·|c|·cos(t - φ) ≤ 1`,
with `φ` the angle of the centre. So the condition is `cos(t - φ) ≤ k` for one number `k`, and the
visible interval is symmetric about the direction *away* from the origin: `t - φ ∈ [acos(k), 2π -
acos(k)]`. `k ≥ 1` means the whole circle is inside (which is exactly the case for every
constant-resistance circle, each of which is tangent to the rim at Γ = 1), `k ≤ -1` means none of
it is.
"""
function _smith_visible_arc(c_re::Float32, c_im::Float32, radius::Float32)::Union{Nothing,Tuple{Float32,Float32}}
    radius <= 0.0f0 && return nothing

    two_pi = 2.0f0 * Float32(pi)
    centre_distance = sqrt(c_re * c_re + c_im * c_im)

    # A circle about the origin is inside or outside as a whole — the formula below divides by the
    # centre distance, which is zero here, and the answer needs no formula anyway.
    if centre_distance < 1f-6
        return radius <= 1.0f0 ? (0.0f0, two_pi) : nothing
    end

    k = (1.0f0 - centre_distance * centre_distance - radius * radius) / (2.0f0 * radius * centre_distance)
    k >= 1.0f0 && return (0.0f0, two_pi)
    k <= -1.0f0 && return nothing

    phi = atan(c_im, c_re)
    half = Float32(pi) - acos(k)
    # Centred on the far side of the circle from the origin, which is the half that is inside.
    return (phi + Float32(pi) - half, 2.0f0 * half)
end

"""
Draw a chain of Γ-space points as one line on the chart. Round caps: adjacent segments of a
tessellated curve meet at an angle, and a round cap is what fills the wedge between them instead of
leaving a notch on the outside of every turn.
"""
function _draw_gamma_polyline(
    gamma_re::Vector{Float32},
    gamma_im::Vector{Float32},
    transform::PlotTransform,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32;
    line_style::LinePattern=SOLID
)
    length(gamma_re) < 2 && return
    draw_polyline(
        current_backend(),
        gamma_re,
        gamma_im,
        transform,
        SMITH_GAMMA_BOUNDS,
        color,
        width,
        line_style,
        ROUND_CAP,
        projection_matrix;
        anti_aliasing_width=anti_aliasing_width
    )
end

"""
Pull a Γ point back inside the rim if it is sitting on or outside it, so the line's anti-aliased
edge does not fringe past the outer circle. Points well inside are returned untouched.
"""
@inline function _smith_clip_to_rim(re::Float32, im::Float32)::Tuple{Float32,Float32}
    magnitude2 = re * re + im * im
    magnitude2 <= SMITH_RIM_CLIP * SMITH_RIM_CLIP && return (re, im)
    scale = SMITH_RIM_CLIP / sqrt(magnitude2)
    return (re * scale, im * scale)
end

"""
The chart's rim, and any arc of it — a circle of unit radius in Γ, tessellated by screen length
like every other curve here.
"""
function _draw_unit_circle(
    transform::PlotTransform,
    chart_radius::Float32,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32;
    start_angle::Float32=0.0f0,
    end_angle::Float32=2.0f0 * Float32(pi)
)
    span = end_angle - start_angle
    span == 0.0f0 && return
    segments = _smith_segments(1.0f0, span, chart_radius)

    gamma_re = Vector{Float32}(undef, segments + 1)
    gamma_im = Vector{Float32}(undef, segments + 1)
    for i in 0:segments
        t = start_angle + span * (Float32(i) / Float32(segments))
        # Half a line width inside the rim, so the outer circle is drawn *on* the boundary rather
        # than straddling it — the same reason every other curve is clipped to `SMITH_RIM_CLIP`.
        gamma_re[i+1], gamma_im[i+1] = _smith_clip_to_rim(cos(t), sin(t))
    end

    _draw_gamma_polyline(gamma_re, gamma_im, transform, color, width, projection_matrix, anti_aliasing_width)
end

"""
A straight line between two Γ points — the real axis, and nothing else so far.
"""
function _draw_gamma_line(
    from_re::Float32, from_im::Float32,
    to_re::Float32, to_im::Float32,
    transform::PlotTransform,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
)
    _draw_gamma_polyline(Float32[from_re, to_re], Float32[from_im, to_im],
        transform, color, width, projection_matrix, anti_aliasing_width)
end

"""
One grid circle, drawn over the part of it that is inside the chart.

Only the visible interval is sampled, so the points spent on a curve are proportional to how much
of it there is to see — see the header comment above. A circle entirely outside the unit disc
(there is none in the standard grid, but a caller may ask for one) draws nothing.
"""
function _draw_smith_circle_arc(
    c_re::Float32,
    c_im::Float32,
    circ_radius::Float32,
    transform::PlotTransform,
    chart_radius::Float32,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
)
    visible = _smith_visible_arc(c_re, c_im, circ_radius)
    visible === nothing && return
    start_angle, span = visible

    segments = _smith_segments(circ_radius, span, chart_radius)
    gamma_re = Vector{Float32}(undef, segments + 1)
    gamma_im = Vector{Float32}(undef, segments + 1)

    for i in 0:segments
        t = start_angle + span * (Float32(i) / Float32(segments))
        gamma_re[i+1], gamma_im[i+1] = _smith_clip_to_rim(
            c_re + circ_radius * cos(t),
            c_im + circ_radius * sin(t))
    end

    _draw_gamma_polyline(gamma_re, gamma_im, transform, color, width, projection_matrix, anti_aliasing_width)
end

function _draw_constant_r_curve(
    r::Float32,
    transform::PlotTransform,
    chart_radius::Float32,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
)
    # Constant-resistance circle: center=(r/(r+1), 0), radius=1/(r+1) in Gamma plane.
    c_re = r / (1.0f0 + r)
    circ_r = 1.0f0 / (1.0f0 + r)
    _draw_smith_circle_arc(c_re, 0.0f0, circ_r, transform, chart_radius, color, width, projection_matrix, anti_aliasing_width)
end

function _draw_constant_x_curve(
    x::Float32,
    transform::PlotTransform,
    chart_radius::Float32,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
)
    if abs(x) < 1f-6
        return
    end
    # Constant-reactance circle: center=(1, 1/x), radius=1/|x| in Gamma plane.
    c_im = 1.0f0 / x
    circ_r = abs(1.0f0 / x)
    _draw_smith_circle_arc(1.0f0, c_im, circ_r, transform, chart_radius, color, width, projection_matrix, anti_aliasing_width)
end

function _draw_constant_g_curve(
    g::Float32,
    transform::PlotTransform,
    chart_radius::Float32,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
)
    # Constant-conductance circle: center=(-g/(g+1), 0), radius=1/(g+1) in Gamma plane.
    c_re = -g / (1.0f0 + g)
    circ_r = 1.0f0 / (1.0f0 + g)
    _draw_smith_circle_arc(c_re, 0.0f0, circ_r, transform, chart_radius, color, width, projection_matrix, anti_aliasing_width)
end

function _draw_constant_b_curve(
    b::Float32,
    transform::PlotTransform,
    chart_radius::Float32,
    color::Vec4f,
    width::Float32,
    projection_matrix::Mat4{Float32},
    anti_aliasing_width::Float32
)
    if abs(b) < 1f-6
        return
    end
    # Constant-susceptance circle: center=(-1, -1/b), radius=1/|b| in Gamma plane.
    c_im = -1.0f0 / b
    circ_r = abs(1.0f0 / b)
    _draw_smith_circle_arc(-1.0f0, c_im, circ_r, transform, chart_radius, color, width, projection_matrix, anti_aliasing_width)
end

# Circles only — real axis is drawn separately after, so it sits above them.
function _draw_smith_grid(
    style::SmithStyle,
    transform::PlotTransform,
    chart_radius::Float32,
    projection_matrix::Mat4{Float32}
)
    aa = style.anti_aliasing_width

    r_vals = Float32[0.0f0, 0.2f0, 0.5f0, 1.0f0, 2.0f0, 5.0f0]
    x_vals = Float32[0.2f0, 0.5f0, 1.0f0, 2.0f0, 5.0f0]

    if style.show_admittance_grid
        adm_color = Vec4f(style.grid_color[1], style.grid_color[2], style.grid_color[3], 0.45f0)
        for g in r_vals
            _draw_constant_g_curve(g, transform, chart_radius, adm_color, style.grid_width, projection_matrix, aa)
        end
        for b in x_vals
            _draw_constant_b_curve(b, transform, chart_radius, adm_color, style.grid_width, projection_matrix, aa)
            _draw_constant_b_curve(-b, transform, chart_radius, adm_color, style.grid_width, projection_matrix, aa)
        end
    end

    for r in r_vals
        _draw_constant_r_curve(r, transform, chart_radius, style.grid_color, style.grid_width, projection_matrix, aa)
    end

    for x in x_vals
        _draw_constant_x_curve(x, transform, chart_radius, style.grid_color, style.grid_width, projection_matrix, aa)
        _draw_constant_x_curve(-x, transform, chart_radius, style.grid_color, style.grid_width, projection_matrix, aa)
    end
end

# The real axis (horizontal) is drawn after all circles so it is on top of them.
function _draw_smith_real_axis(
    style::SmithStyle,
    transform::PlotTransform,
    projection_matrix::Mat4{Float32}
)
    # Rim to rim along Γ's real axis, ending just inside the outer circle for the same reason every
    # other curve does.
    _draw_gamma_line(
        -SMITH_RIM_CLIP, 0.0f0,
        SMITH_RIM_CLIP, 0.0f0,
        transform,
        style.axis_color,
        style.axis_width,
        projection_matrix,
        style.anti_aliasing_width
    )
end

function _draw_smith_outer_circle(
    style::SmithStyle,
    transform::PlotTransform,
    chart_radius::Float32,
    projection_matrix::Mat4{Float32}
)
    _draw_unit_circle(
        transform,
        chart_radius,
        style.outer_circle_color,
        style.outer_circle_width,
        projection_matrix,
        style.anti_aliasing_width
    )
end

function _draw_smith_labels(
    style::SmithStyle,
    center_x::Float32,
    center_y::Float32,
    chart_radius::Float32,
    projection_matrix::Mat4{Float32}
)
    if !style.show_labels
        return
    end

    text_style = TextStyle(size_points=style.label_size_points, color=style.label_color)
    font = get_font(text_style)

    # Resistance labels centered on the real-axis crossing of each circle: Γ = (r - 1) / (r + 1)
    labels = [
        ("0", -1.0f0),
        ("0.2", -0.6667f0),
        ("0.5", -0.3333f0),
        ("1", 0.0f0),
        ("2", 0.3333f0),
        ("5", 0.6667f0),
        ("inf", 1.0f0)
    ]

    label_gap = 0.03f0 * chart_radius  # Gap between text bottom and the real axis
    for (txt, gx) in labels
        tx = center_x + gx * chart_radius
        draw_text_anchored(font, txt, tx, center_y - label_gap, text_style.size_points, projection_matrix, style.label_color;
            anchor_x=:center, anchor_y=:bottom)
    end

    # Reactance labels just right of the vertical center line, symmetric about the real axis
    draw_text_anchored(font, "+j", center_x + 0.03f0 * chart_radius, center_y - 0.78f0 * chart_radius, text_style.size_points, projection_matrix, style.label_color;
        anchor_x=:left, anchor_y=:middle)
    draw_text_anchored(font, "-j", center_x + 0.03f0 * chart_radius, center_y + 0.78f0 * chart_radius, text_style.size_points, projection_matrix, style.label_color;
        anchor_x=:left, anchor_y=:middle)
end

function _draw_trace(
    trace::SmithTrace,
    style::SmithStyle,
    transform::PlotTransform,
    center_x::Float32,
    center_y::Float32,
    chart_radius::Float32,
    projection_matrix::Mat4{Float32}
)
    if trace.muted
        return
    end

    n = min(length(trace.gamma_re), length(trace.gamma_im))
    if n < 1
        return
    end

    # The trace's own Γ points, kept in Γ space — the transform maps them on the GPU, so a pan, a
    # zoom or a resize re-draws them without touching the buffer they live in.
    gamma_re = Vector{Float32}(undef, n)
    gamma_im = Vector{Float32}(undef, n)

    for i in 1:n
        re = trace.gamma_re[i]
        im = trace.gamma_im[i]

        # A NaN, or a sample outside the unit disc, becomes a gap: the polyline shader collapses
        # any instance with a NaN endpoint to zero area, so the trace breaks there rather than
        # running a line to a point the chart cannot show.
        if isnan(re) || isnan(im) || re * re + im * im > 1.0f0
            gamma_re[i] = NaN32
            gamma_im[i] = NaN32
            continue
        end

        gamma_re[i], gamma_im[i] = _smith_clip_to_rim(re, im)
    end

    trace.show_line && _draw_gamma_polyline(gamma_re, gamma_im, transform, trace.color, trace.width,
        projection_matrix, style.anti_aliasing_width; line_style=trace.line_style)

    if style.show_markers && trace.show_markers
        marker_x = Float32[]
        marker_y = Float32[]
        identity_transform(x, y) = (x, y)
        for i in 1:n
            re = trace.gamma_re[i]
            im = trace.gamma_im[i]
            if isnan(re) || isnan(im)
                continue
            end
            if re * re + im * im > 1.0001f0
                continue
            end
            sx, sy = _smith_data_to_screen(re, im, center_x, center_y, chart_radius)
            push!(marker_x, sx)
            push!(marker_y, sy)
        end

        if !isempty(marker_x)
            draw_scatter_plot(
                marker_x,
                marker_y,
                identity_transform,
                something(trace.marker_color, style.marker_fill_color),
                style.marker_border_color,
                trace.marker_size,
                style.marker_border_width,
                CIRCLE,
                projection_matrix;
                anti_aliasing_width=style.anti_aliasing_width
            )
        end
    end
end

"""
Draw the chart itself into `(x, y, width, height)`.

Split out of `interpret_view` so the cached path (which renders it at a framebuffer's origin)
and the vector path (which renders it in place) share one definition of what a Smith chart is.
"""
function render_smith_content(
    view::SmithPlotView,
    x_points::Float32,
    y_points::Float32,
    width_points::Float32,
    height_points::Float32,
    projection_matrix::Mat4{Float32}
)
    s = view.style

    layout = smith_chart_layout(view.state, s, x_points, y_points, width_points, height_points)
    layout === nothing && return nothing
    center_x, center_y, chart_radius = layout

    # Render order: admittance circles → impedance circles → real axis
    # → labels → data traces → outer boundary (topmost)
    # Γ -> these coordinates, applied in the vertex shader for every curve on the chart. Built
    # once here so the grid, the axis, the traces and the rim cannot disagree about where Γ = 1 is.
    transform = _smith_transform(center_x, center_y, chart_radius)

    _draw_smith_grid(s, transform, chart_radius, projection_matrix)
    _draw_smith_real_axis(s, transform, projection_matrix)
    _draw_smith_labels(s, center_x, center_y, chart_radius, projection_matrix)

    for tr in view.traces
        _draw_trace(tr, s, transform, center_x, center_y, chart_radius, projection_matrix)
    end

    _draw_smith_outer_circle(s, transform, chart_radius, projection_matrix)
    return nothing
end

function interpret_view(
    view::SmithPlotView,
    x_points::Float32,
    y_points::Float32,
    width_points::Float32,
    height_points::Float32,
    projection_matrix::Mat4{Float32},
    cursor_position::Point2f,
    window_size::Size
)
    # A vector backend has no texture to cache or blit, and content rendered into the cache's
    # framebuffer would land at that framebuffer's origin. Draw straight to the destination
    # instead (see `vector_output`).
    if vector_output(current_backend())
        draw_plot_background(view.style.background_color, x_points, y_points, width_points, height_points, projection_matrix)
        # Zoomed in, the chart is larger than its rectangle; the framebuffer path is clipped by the
        # framebuffer's own edges, this one has to be told.
        if smith_view_is_zoomed(view.state)
            with_local_clip(Rectangle(x_points, y_points, width_points, height_points)) do
                render_smith_content(view, x_points, y_points, width_points, height_points, projection_matrix)
            end
        else
            render_smith_content(view, x_points, y_points, width_points, height_points, projection_matrix)
        end
        return
    end

    # Use same render-cache approach as Plot/PolarPlot for performance.
    scale_factor = render_scale()

    cache_width_pixels, cache_height_pixels = render_cache_pixel_size(width_points, height_points, scale_factor)

    if cache_width_pixels <= 0 || cache_height_pixels <= 0
        return
    end

    cache = get_render_cache(view.state.cache_id)
    content_hash = hash((view.traces, view.style, view.state))
    bounds_pixels = (
        Float32(x_points) * scale_factor,
        Float32(y_points) * scale_factor,
        Float32(cache_width_pixels),
        Float32(cache_height_pixels)
    )

    needs_redraw = should_invalidate_cache(cache, content_hash, bounds_pixels)

    if needs_redraw || !cache.is_valid
        if cache.framebuffer === nothing || cache.cache_width != cache_width_pixels || cache.cache_height != cache_height_pixels
            framebuffer, color_texture, depth_texture = create_render_framebuffer(cache_width_pixels, cache_height_pixels; with_depth=false)
            update_cache!(cache, framebuffer, color_texture, depth_texture, content_hash, bounds_pixels)
        else
            update_cache!(cache, content_hash, bounds_pixels)
        end

        push_framebuffer!(cache.framebuffer)
        push_viewport!(Int32(0), Int32(0), cache.cache_width, cache.cache_height)

        try
            s = view.style
            clear_color_buffer(s.background_color[1], s.background_color[2], s.background_color[3], s.background_color[4]; depth=true)

            fb_projection = get_orthographic_matrix(0.0f0, width_points, height_points, 0.0f0, -1.0f0, 1.0f0)
            render_smith_content(view, 0.0f0, 0.0f0, width_points, height_points, fb_projection)
        finally
            pop_viewport!()
            pop_framebuffer!()
        end
    end

    if cache.is_valid && cache.color_texture !== nothing
        draw_cached_texture(current_backend(), cache.color_texture, x_points, y_points, width_points, height_points, projection_matrix)
    end
end
