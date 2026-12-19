# Formula

LaTeX mathematics, typeset — on its own, in Markdown, and on plot axes.

````@example Formula
using Fugl
using Main.DocsPalette

style = FormulaStyle(text_style=TextStyle(font_cache_key=Fugl.MATH_FONT_CACHE_KEY, size_points=22, color=TEXT))

function MyApp()
    Container(IntrinsicColumn([
            Formula(raw"x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}"; style=style),
            Formula(raw"\sum_{n=1}^{\infty} \frac{1}{n^2} = \frac{\pi^2}{6} \qquad \int_0^1 x^2\,dx = \frac{1}{3}"; style=style),
            Formula(raw"\mathbf{S} = \begin{pmatrix} S_{11} & S_{12} \\ S_{21} & S_{22} \end{pmatrix}"; style=style),
            Formula(raw"|x| = \begin{cases} x & \text{if } x \ge 0 \\ -x & \text{otherwise} \end{cases}"; style=style),
            Formula(raw"\nabla \times \vec{E} = -\frac{\partial \vec{B}}{\partial t} \quad \left[ \frac{1}{1 + \left( \frac{\omega}{\omega_c} \right)^{2n}} \right]^{1/2}"; style=style),
        ]), style=demo_page())
end

screenshot(MyApp, "formula.svg", 640, 480);
nothing #hide
````

![Formula](formula.svg)

## In Markdown

````@example FormulaMarkdown
using Fugl
using Main.DocsPalette

text = raw"""
A load $Z_L$ on a line of impedance $Z_0$ reflects $\Gamma = \frac{Z_L - Z_0}{Z_L + Z_0}$.

$$
Z_{in} = Z_0 \frac{Z_L + j Z_0 \tan(\beta \ell)}{Z_0 + j Z_L \tan(\beta \ell)}
$$

```math
\sum_{k=0}^{N-1} x[k]\, e^{-j 2\pi k n / N} = X[n]
```

Money stays prose: $5 and $6.
"""

function MyApp()
    Container(Markdown(text; style=demo_markdown()), style=demo_page())
end

screenshot(MyApp, "formula_markdown.svg", 640, 300);
nothing #hide
````

![Formula in Markdown](formula_markdown.svg)

## On plot axes

````@example FormulaAxes
using Fugl
using Main.DocsPalette

frequency = collect(range(0.05f0, 4.0f0; length=200))
gain_db(order) = Float32[-10 * log10(1 + f^(2order)) for f in frequency]

function MyApp()
    Card("Formula in Plot Axes",
        Plot(
            AbstractPlotElement[LinePlotElement(gain_db(n); x_data=frequency, color=TRACE_COLORS[n], width=2.5f0) for n in 1:4],
            demo_plot_style(x_label=raw"Frequency $\omega / \omega_c$", y_label=raw"$|H(j\omega)|^2$ [dB]",
                show_x_label=true, show_y_label=true)),
        style=demo_card(),
        title_style=demo_title()
        )
end

screenshot(MyApp, "formula_axes.svg", 640, 360);
nothing #hide
````

![Formulas on plot axes](formula_axes.svg)
