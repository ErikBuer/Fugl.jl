using Fugl

# The docs examples' palette, so this looks like the docs.
include(joinpath(@__DIR__, "..", "docs", "src", "palette.jl"))
using .DocsPalette

# Typeset mathematics: a formula you edit, a gallery, Markdown with `$…$` and `$$…$$`, and plot axes
# named with formulas. The buttons below save the page as SVG with its text as text or as outlines, and
# open the file. Run from the repository root: `julia --project test/formula_demo.jl`.

const TITLE = demo_muted_text(size_points=14)
formula_style(size; padding=2) =
    FormulaStyle(text_style=TextStyle(font_cache_key=Fugl.MATH_FONT_CACHE_KEY, size_points=size, color=TEXT), padding=padding)

const editor_state = Ref(EditorState(raw"\mathbf{S} = \begin{pmatrix} S_{11} & S_{12} \\ S_{21} & S_{22} \end{pmatrix}, \quad \Gamma_{in} = S_{11} + \frac{S_{12} S_{21} \Gamma_L}{1 - S_{22} \Gamma_L}"))
const markdown_selection = Ref(MarkdownSelection())
const plot_state = Ref(PlotState())

const GALLERY = [
    raw"x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}",
    raw"\sum_{n=1}^{\infty} \frac{1}{n^2} = \frac{\pi^2}{6} \qquad \int_0^{\infty} e^{-x^2}\,dx = \frac{\sqrt{\pi}}{2}",
    raw"f'(x) = \lim_{h \to 0} \frac{f(x+h) - f(x)}{h}",
    raw"\nabla \times \vec{E} = -\frac{\partial \vec{B}}{\partial t}, \quad \nabla \cdot \vec{D} = \rho",
    raw"|x| = \begin{cases} x & \text{if } x \ge 0 \\ -x & \text{otherwise} \end{cases}",
    raw"\left[ \frac{1}{1 + \left( \frac{\omega}{\omega_c} \right)^{2n}} \right]^{1/2} \sqrt[3]{\hat{x}\,\bar{y}}",
]

const DOCUMENT = raw"""
## Matched lines

A load $Z_L$ on a line of impedance $Z_0$ reflects $\Gamma = \frac{Z_L - Z_0}{Z_L + Z_0}$ of the
incident wave, so the return loss is $-20 \log_{10} |\Gamma|$ dB. A line of length $\ell$ turns it into

$$
Z_{in} = Z_0 \frac{Z_L + j Z_0 \tan(\beta \ell)}{Z_0 + j Z_L \tan(\beta \ell)}, \qquad \beta = \frac{2\pi}{\lambda}
$$

- A quarter-wave line, $\beta\ell = \pi/2$, gives $Z_{in} = Z_0^2 / Z_L$.
- Dollars as money stay prose: it costs $5, not $6. Select this text and copy it.
"""

# A Butterworth low-pass of orders 1 to 4: |S21|² = 1 / (1 + (f/fc)^2n), in dB.
const FREQUENCY = collect(range(0.05f0, 4.0f0; length=400))
butterworth_db(order) = Float32[-10 * log10(1 + f^(2order)) for f in FREQUENCY]

function editor_panel()
    Container(IntrinsicColumn([
        TextLabel("Type LaTeX — it is set as you type"; style=TITLE, horizontal_align=:left),
        FixedHeight(CodeEditor(editor_state[]; style=demo_code_editor(), on_state_change=state -> editor_state[] = state), 90.0f0),
        FixedHeight(Formula(editor_state[].text; style=formula_style(24)), 120.0f0),
    ]); style=demo_card())
end

function gallery_panel()
    Container(IntrinsicColumn(vcat(
        AbstractView[TextLabel("Formula"; style=TITLE, horizontal_align=:left)],
        AbstractView[Formula(source; style=formula_style(20; padding=5), horizontal_align=:left) for source in GALLERY],
    )); style=demo_card())
end

function markdown_panel()
    Container(Markdown(DOCUMENT;
        style=demo_markdown(),
        selection=markdown_selection[],
        on_selection_change=selection -> markdown_selection[] = selection); style=demo_card())
end

function plot_panel()
    elements = AbstractPlotElement[LinePlotElement(butterworth_db(order); x_data=FREQUENCY, color=TRACE_COLORS[order],
        width=2.5f0) for order in 1:4]
    Container(Plot(elements,
        demo_plot_style(show_grid=true, x_label=raw"Frequency $f / f_c$", y_label=raw"$|S_{21}|^2$ [dB]",
            show_x_label=true, show_y_label=true),
        plot_state[], state -> plot_state[] = state); style=demo_card())
end

formula_page() = Container(Row([
        # The gallery as tall as its formulas, the editor what is left: an even split ran the
        # last formula out of its card on a short window.
        IntrinsicColumn([FlexibleHeight(editor_panel()), IntrinsicHeight(gallery_panel())]),
        Column([markdown_panel(), plot_panel()]),
    ]); style=demo_page(padding=8.0f0))

# --- Saving the page as SVG, its text written in different ways ---

const EXPORT_DIRECTORY = joinpath(@__DIR__, "test_output")
const export_message = Ref("Saved into test/test_output and opened in the default viewer")

open_command(path) = Sys.isapple() ? `open $path` : Sys.iswindows() ? `cmd /c start "" $path` : `xdg-open $path`

function export_page(name; missing_font=false, kwargs...)
    svg = render_svg(formula_page; width=1300.0f0, height=890.0f0, kwargs...)
    # With the font installed, text and outlines look the same. Asking for a font nobody has shows the
    # text as a machine without it does.
    missing_font && (svg = replace(svg, "font-family=\"JuliaMono" => "font-family=\"NoSuchFont"))
    path = joinpath(mkpath(EXPORT_DIRECTORY), "$name.svg")
    write(path, svg)
    export_message[] = "$name.svg: $(round(Int, filesize(path) / 1000)) kB"
    run(open_command(path); wait=false)
    return nothing
end

const EXPORTS = [
    ("Text", () -> export_page("formulas_text")),
    ("Text, font not installed", () -> export_page("formulas_text_missing_font"; missing_font=true)),
    ("Outlines", () -> export_page("formulas_outlines"; text_as_outlines=true)),
]
const export_interactions = [Ref(InteractionState()) for _ in EXPORTS]

export_button(index) = TextButton(EXPORTS[index][1];
    on_click=EXPORTS[index][2],
    text_style=demo_text(size_points=14),
    container_style=demo_button(),
    hover_style=demo_button_hover(),
    pressed_style=demo_button_pressed(),
    interaction_state=export_interactions[index][],
    on_interaction_state_change=state -> export_interactions[index][] = state)

export_bar() = Container(IntrinsicRow([
        IntrinsicWidth(TextLabel("Save as SVG:"; style=TITLE)),
        [export_button(index) for index in eachindex(EXPORTS)]...,
        TextLabel(export_message[]; style=TITLE, horizontal_align=:left),
    ], spacing=10.0); style=demo_card())

# The page takes the height the buttons leave.
MyApp() = IntrinsicColumn([formula_page(), IntrinsicHeight(export_bar())], spacing=0.0)

Fugl.run(MyApp; title="Formulas", window_width_points=1300, window_height_points=960)
