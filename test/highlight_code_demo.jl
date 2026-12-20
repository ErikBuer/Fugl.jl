using Fugl
using Fugl: Point3f, SurfaceElement

# A code editor beside a 3D vector field, and below them typeset mathematics in a document and on a
# plot's axes: the companion to highlight_demo.jl, the same width, so their pictures stack.

# The docs examples' palette, so this looks like the docs.
include(joinpath(@__DIR__, "..", "docs", "src", "palette.jl"))
using .DocsPalette

# --- Right: a surface and its normals (test/vector3_plot_demo.jl) ---

normal_height(x, y) = exp(-(x^2 + y^2) / 4) * cos(x)

normals_surface = SurfaceElement(
    Float32[normal_height(x, y) for x in range(-3, 3, length=64), y in range(-3, 3, length=64)];
    x_range=(-3, 3), y_range=(-3, 3), colormap=:viridis)

# One unit normal, (−∂f/∂x, −∂f/∂y, 1) normalized, per point of a coarse grid.
function surface_normals(f; step=0.4)
    origins = Point3f[]
    vectors = Point3f[]
    for x in range(-2.6, 2.6, length=9), y in range(-2.6, 2.6, length=9)
        dx = (f(x + step / 2, y) - f(x - step / 2, y)) / step
        dy = (f(x, y + step / 2) - f(x, y - step / 2)) / step
        norm = sqrt(dx^2 + dy^2 + 1)
        push!(origins, Point3f(x, y, f(x, y)))
        push!(vectors, Point3f(-dx / norm, -dy / norm, 1 / norm))
    end
    return origins, vectors
end

normal_origins, normal_vectors = surface_normals(normal_height)

normals_state = Ref(Plot3State(; azimuth=-1.0f0, elevation=0.45f0))

NormalsPanel() = Plot3(
    AbstractPlotElement[
        normals_surface,
        Vector3Element(normal_origins, normal_vectors;
            scale=0.7f0, color=SECONDARY, width=2.0f0, head_size=9.0f0, label="normals"),
    ],
    demo_plot3_style(x_label="x", y_label="y", z_label="z"),
    normals_state[],
    (s) -> normals_state[] = s
)

# --- Left: a code editor (docs/src/Components/code_editor.md), holding the code for the normals ---

code_editor_state = Ref(EditorState("""# One unit normal per point of a coarse grid
function surface_normals(f; step=0.4)
    origins = Point3f[]
    vectors = Point3f[]
    grid = range(-2.6, 2.6, length=9)
    for x in grid, y in grid
        dx = (f(x + step / 2, y) - f(x - step / 2, y)) / step
        dy = (f(x, y + step / 2) - f(x, y - step / 2)) / step
        norm = sqrt(dx^2 + dy^2 + 1)
        push!(origins, Point3f(x, y, f(x, y)))
        push!(vectors, Point3f(-dx / norm, -dy / norm, 1 / norm))
    end
    return origins, vectors
end"""))

function CodePanel()
    CodeEditor(code_editor_state[];
        style=demo_code_editor(),
        on_state_change=(s) -> code_editor_state[] = s
    )
end
# --- Below left: Markdown with formulas (docs/src/Components/formula.md) ---

const filter_text = raw"""
## Butterworth low-pass

The gain of an order-$n$ filter falls off past its cutoff $\omega_c$ as

$$
|H(j\omega)|^2 = \frac{1}{1 + \left( \frac{\omega}{\omega_c} \right)^{2n}}
$$

so every order meets at $-3$ dB at $\omega = \omega_c$, and far above it the slope is $-20n$ dB per decade.
"""

markdown_selection = Ref(MarkdownSelection())

MarkdownPanel() = Markdown(filter_text; style=demo_markdown(), selection=markdown_selection[],
    on_selection_change=(s) -> markdown_selection[] = s)

# --- Below right: that gain, its axes named with formulas ---

frequency = collect(range(0.05f0, 4.0f0; length=400))
gain_db(order) = Float32[-10 * log10(1 + f^(2order)) for f in frequency]

gain_state = Ref(PlotState())

GainPanel() = Plot(
    AbstractPlotElement[LinePlotElement(gain_db(order); x_data=frequency, color=TRACE_COLORS[order], width=2.5f0)
                        for order in 1:4],
    demo_plot_style(show_grid=true, x_label=raw"Frequency $\omega / \omega_c$", y_label=raw"$|H(j\omega)|^2$ [dB]",
        show_x_label=true, show_y_label=true),
    gain_state[],
    (s) -> gain_state[] = s
)

# --- Two rows, side by side ---

panel(title, content) = Card(title, content; style=demo_card(), title_style=demo_title())

function MyApp()
    Container(
        Column([
            Row([
                panel("Code Editor", CodePanel()),
                panel("Surface Normals", NormalsPanel()),
            ], spacing=20.0),
            Row([
                Card(MathLabel(raw"Markdown: $\omega_c = 2\pi f_c$"; style=demo_title(), horizontal_align=:left),
                    MarkdownPanel(); style=demo_card()),
                panel("Formulas on the Axes", GainPanel()),
            ], spacing=20.0),
        ], spacing=20.0),
        style=demo_page()
    )
end

# Save a picture of it instead of opening a window:
#screenshot(MyApp, "highlight_code_demo.svg", 1500, 960)

Fugl.run(MyApp, title="Fugl Highlights: Code and 3D", window_width_points=1500, window_height_points=960)
