using Fugl
using Fugl: Text, TextStyle, Vec4f, Container, ContainerStyle, IntrinsicColumn, IntrinsicHeight,
    CylindricalPlot, Plot3State, Line3Element, Scatter3Element, Point3f, HorizontalSlider, SliderState,
    cylindrical_state, cylindrical_style, plot3_radial_limits, colormap_color

# A dark palette, as the spherical plot demo uses: light lines and labels on a near-black ground.
const INK = Vec4f(0.90, 0.90, 0.95, 1.0)
const BACKGROUND = Vec4f(0.08, 0.10, 0.14, 1.0)
const PANEL = Vec4f(0.15, 0.15, 0.18, 1.0)
const EDGE = Vec4f(0.25, 0.25, 0.30, 1.0)

const DARK_CYLINDER_STYLE = cylindrical_style(
    background_color=BACKGROUND,
    shell_color=Vec4f(0.30, 0.30, 0.36, 1.0),      # The wall, subdued
    ring_color=Vec4f(0.45, 0.45, 0.52, 1.0),       # Value rings on the floor, a step brighter
    spoke_color=Vec4f(0.55, 0.55, 0.62, 1.0),      # The named azimuths, brighter still
    axis_color=Vec4f(0.55, 0.55, 0.62, 1.0),
    label_color=INK,
    label_size_points=12.0f0,
    ring_step=10.0f0,
    label="dB",                                     # The radial unit — the component has no opinion
    z_label="GHz"                                   # The stacking axis
)

const SPEED_OF_LIGHT = 299_792_458.0

"""
The azimuth cut of a uniform linear array along y, steered to `steer` (radians from +x), at
`frequency_ghz`, normalized to its peak, in dB with a floor at `floor_db`.

The elements are half a wavelength apart at 3 GHz, so below it the beam is broad and above it
grating lobes come in — which is what stacking cuts over frequency is for seeing.
"""
function array_cut_db(phi, frequency_ghz; elements=8, spacing=0.05, steer=0.0, floor_db=-40.0)
    k = 2π * frequency_ghz * 1e9 / SPEED_OF_LIGHT
    psi = k * spacing * (sin(phi) - sin(steer))
    factor = abs(sin(psi / 2)) < 1e-9 ? 1.0 : abs(sin(elements * psi / 2) / (elements * sin(psi / 2)))
    return max(20 * log10(max(factor, 1e-12)), floor_db)
end

function cylindrical_plot_demo()
    phi = range(0, 2π, length=361)       # ends inclusive, so each cut closes on itself
    frequencies = 1.0:1.0:5.0

    # The scale is set, not auto: on a dB scale the interesting range is a fixed depth below the
    # peak, not all the way down to the floor of the computed nulls.
    state = Ref(cylindrical_state(; azimuth=-0.9f0, elevation=0.5f0, r_min=-30, r_max=0,
        auto_scale=false, z_aspect=1.2, cache_id=UInt64(0x7)))
    steer = Ref(SliderState(0.0, -Float64(π) / 2, Float64(π) / 2))

    hint(text) = IntrinsicHeight(Text(text; style=TextStyle(size_points=13, color=INK)))

    function ui()
        steering = steer[].value
        elements = AbstractPlotElement[]
        for (index, frequency) in enumerate(frequencies)
            # One colour per frequency, through the colormap, so a cut can be followed up the stack.
            red, green, blue = colormap_color(:plasma, 0.15f0 + 0.75f0 * Float32((index - 1) / (length(frequencies) - 1)))
            color = Vec4f(red, green, blue, 1.0)
            # (ρ, φ, z) with ρ the gain: read on the plot's radial scale because it is given in the
            # plot's own system (`coords=:cylindrical`).
            push!(elements, Line3Element(
                [Point3f(array_cut_db(p, frequency; steer=steering), p, frequency) for p in phi];
                coords=:cylindrical, width=2.0, color=color, label="$(frequency) GHz"))
        end
        # Where the beam was steered to, on the wall at every frequency: every cut's main lobe
        # touches these. A linear array cannot tell its two sides apart, so the lobe mirrored about
        # its axis (at 180° − the steering) reaches the wall too; above 3 GHz the other lobes that
        # reach it are grating lobes.
        push!(elements, Scatter3Element([Point3f(0, steering, frequency) for frequency in frequencies];
            coords=:cylindrical, marker_size=8, color=Vec4f(0.95, 0.95, 1.0, 1.0)))

        r_min, r_max = plot3_radial_limits(state[].axes, elements)
        readout = string("Steered to ", round(Int, rad2deg(steering)), "°   ·   Scale: ",
            round(r_min, digits=1), " … ", round(r_max, digits=1), " dB",
            state[].axes.auto_scale ? "  (auto)" : "")

        plot = CylindricalPlot(elements, DARK_CYLINDER_STYLE, state[], (new_state) -> state[] = new_state)

        return Container(
            IntrinsicColumn(AbstractView[
                    hint("An 8-element array, its azimuth cut stacked over frequency"),
                    hint("Drag to turn  ·  Ctrl/Cmd + scroll: outer limit  ·  Ctrl/Cmd + Shift + scroll: inner limit"),
                    hint(readout),
                    IntrinsicHeight(HorizontalSlider(steer[]; on_state_change=(s) -> steer[] = s)),
                    Container(plot; style=ContainerStyle(background_color=BACKGROUND,
                        border_color=EDGE, border_width=1.5f0, padding=6.0f0, corner_radius=6.0f0))
                ], spacing=6.0f0);
            style=ContainerStyle(background_color=PANEL, padding=10.0f0)
        )
    end

    Fugl.run(ui; title="Cylindrical plot demo", window_width_points=900, window_height_points=860)
end

cylindrical_plot_demo()
