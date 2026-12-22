using Fugl
using Fugl: TextStyle, TextField, TextBoxStyle, EditorState, Vec4f, Container, ContainerStyle,
    IntrinsicColumn, IntrinsicRow, IntrinsicHeight, FixedWidth,
    SphericalPlot, PatternElement, Plot3Style, Plot3State, SphericalAxes, SphericalAxesStyle,
    Scatter3Element, Line3Element, Point3f, spherical_state, spherical_style, plot3_radial_limits

# A dark palette, as the polar plot demo uses: light lines and labels on a near-black ground.
const INK = Vec4f(0.90, 0.90, 0.95, 1.0)
const BACKGROUND = Vec4f(0.08, 0.10, 0.14, 1.0)
const PANEL = Vec4f(0.15, 0.15, 0.18, 1.0)
const EDGE = Vec4f(0.25, 0.25, 0.30, 1.0)

const DARK_PATTERN_STYLE = spherical_style(
    background_color=BACKGROUND,
    shell_color=Vec4f(0.30, 0.30, 0.36, 1.0),      # The shell, subdued
    ring_color=Vec4f(0.45, 0.45, 0.52, 1.0),       # Value rings, a step brighter
    spoke_color=Vec4f(0.55, 0.55, 0.62, 1.0),      # The named planes, brighter still
    spoke_width=1.2f0,
    mesh_color=Vec4f(0.85, 0.85, 0.90, 0.30),      # Only drawn when the camera asks for outlines
    label_color=INK,
    label_size_points=12.0f0,
    ring_step=10.0f0,
    label="dBi"                                     # The unit — the component has no opinion
)

const FIELD_STYLE = TextBoxStyle(
    text_style=TextStyle(size_points=13, color=INK),
    background_color_unfocused=Vec4f(0.12, 0.12, 0.16, 1.0),
    background_color_focused=Vec4f(0.18, 0.18, 0.24, 1.0),
    border_color=EDGE,
    border_width=1.0f0,
    corner_radius=4.0f0,
    padding=4.0f0
)

"""
A uniform 8×8 array over a ground plane: a separable array factor over the two axes, times a
`cos^1.2` element pattern, at 14.2 dBi, in **absolute** dBi.

Defined over **half a sphere** — `theta_range=(0, π/2)` — which is what an array over a ground
plane actually is, and what the plot is handed.
"""
function demo_array_pattern(; theta_count=90, phi_count=180, elements=8, spacing=0.5, peak_dbi=14.2)
    theta = range(0, π / 2, length=theta_count)
    # Ends inclusive: the last azimuth sample is the first direction again, which is what closes
    # the shell (see `pattern_sample_angles`).
    phi = range(0, 2π, length=phi_count)

    values = Matrix{Float32}(undef, theta_count, phi_count)
    for (i, t) in enumerate(theta), (j, p) in enumerate(phi)
        array_factor(direction) = abs(direction) < 1e-9 ? Float64(elements) :
                                  abs(sin(elements * π * spacing * direction) / sin(π * spacing * direction))
        u = sin(t) * cos(p)
        v = sin(t) * sin(p)
        element = max(cos(t), 0.0)^1.2
        power = (array_factor(u) * array_factor(v) * element / elements^2)^2
        values[i, j] = Float32(peak_dbi + 10 * log10(max(power, 1e-9)))
    end
    return values
end

"""
Read a list of angles in degrees — "0, 90" — as radians. Whatever cannot be parsed is dropped, so a
half-typed entry leaves the plot showing what it showed rather than flickering to nothing.
"""
function parse_angles(text::AbstractString)::Vector{Float32}
    angles = Float32[]
    for piece in split(text, r"[,;\s]+"; keepempty=false)
        value = tryparse(Float64, piece)
        value === nothing || push!(angles, Float32(deg2rad(value)))
    end
    return angles
end

"""
Read a range in degrees — "0 360" — as radians, or `nothing` when it is not a range yet.
"""
function parse_range(text::AbstractString)
    angles = parse_angles(text)
    length(angles) == 2 || return nothing
    angles[2] > angles[1] || return nothing
    return (angles[1], angles[2])
end

function spherical_plot_demo()
    dpi_ref = create_dpi_scaling_ref()

    # values[θ, φ] — θ from +z, φ from +x.
    values = demo_array_pattern()
    theta = range(0, π / 2, length=size(values, 1))
    phi = range(0, 2π, length=size(values, 2))
    pattern = PatternElement(values; theta_range=(0, π / 2), colormap=:viridis, label="8×8 array")
    # Read on the plot's own scale, because they are given in its own system: the φ = 0 cut traced
    # on the pattern at its gain, and the peak marked at its gain (`coords=:spherical`). The cut is
    # drawn half a dB proud of the shell: lying exactly on it, the facets would hide stretches of it.
    cut = Line3Element([Point3f(values[i, 1] + 0.5f0, theta[i], 0) for i in eachindex(theta)];
        coords=:spherical, width=2.0, color=Vec4f(1.0, 0.55, 0.25, 1.0), label="φ = 0 cut")
    peak = argmax(values)
    marker = Scatter3Element([Point3f(values[peak], theta[peak[1]], phi[peak[2]])];
        coords=:spherical, marker_size=10, color=Vec4f(0.95, 0.25, 0.25, 1.0), label="Peak")
    elements = AbstractPlotElement[pattern, cut, marker]

    # The scale is set, not auto: on a dB scale the interesting range is a fixed depth below the
    # peak, not all the way down to the deepest computed null.
    state = Ref(spherical_state(; azimuth=-0.9f0, elevation=0.45f0,
        r_min=-25.8f0, r_max=14.2f0, auto_scale=false, cache_id=UInt64(0x6)))

    planes_field = Ref(EditorState("0, 90, 180, 270"))
    azimuth_field = Ref(EditorState("0, 360"))

    label(text) = FixedWidth(IntrinsicHeight(
            TextLabel(text; style=TextStyle(size_points=13, color=INK), horizontal_align=:left)), 120.0f0)
    hint(text) = IntrinsicHeight(TextLabel(text; style=TextStyle(size_points=13, color=INK)))

    function ui()
        # The typed planes are the spokes the plot names; the typed range is what it shows of the
        # azimuth. Both are read every frame, so the picture follows the text as it is typed.
        planes = parse_angles(planes_field[].text)
        style = isempty(planes) ? DARK_PATTERN_STYLE :
                Plot3Style(DARK_PATTERN_STYLE; axes_style=SphericalAxesStyle(DARK_PATTERN_STYLE.axes_style; spoke_angles=planes))

        azimuth_range = parse_range(azimuth_field[].text)
        axes = state[].axes
        shown = azimuth_range === nothing ? state[] :
                Plot3State(state[]; axes=SphericalAxes(axes; phi_limits=azimuth_range))

        r_min, r_max = plot3_radial_limits(shown.axes, elements)
        scale = string("Scale: ", round(r_min, digits=1), " … ", round(r_max, digits=1), " dBi",
            shown.axes.auto_scale ? "  (auto)" : "")

        plot = SphericalPlot(elements, style, shown,
            # Only the parts the plot owns come back — the view range the fields drive is theirs.
            (new_state) -> state[] = Plot3State(new_state;
                axes=SphericalAxes(new_state.axes; phi_limits=state[].axes.phi_limits)))

        field(state_ref) = TextField(state_ref[]; style=FIELD_STYLE,
            on_state_change=(new_state) -> state_ref[] = new_state)

        return Container(
            IntrinsicColumn(AbstractView[
                    hint("Drag to turn  ·  Ctrl/Cmd + scroll: outer limit  ·  Ctrl/Cmd + Shift + scroll: inner limit"),
                    hint(scale),
                    IntrinsicHeight(IntrinsicRow(AbstractView[
                        label("Cut planes [°]:"), field(planes_field)], spacing=6.0f0)),
                    IntrinsicHeight(IntrinsicRow(AbstractView[
                        label("Azimuth [°]:"), field(azimuth_field)], spacing=6.0f0)),
                    Container(plot; style=ContainerStyle(background_color=BACKGROUND,
                        border_color=EDGE, border_width=1.5f0, padding=6.0f0, corner_radius=6.0f0))
                ], spacing=6.0f0);
            style=ContainerStyle(background_color=PANEL, padding=10.0f0)
        )
    end

    Fugl.run(ui; title="Radiation pattern demo", window_width_points=900, window_height_points=860,
        dpi_scaling=dpi_ref)
end

spherical_plot_demo()
