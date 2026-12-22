using Test
using Fugl
using Fugl.Math: MathRow, MathSymbol, MathText, MathOperator, MathScripts, MathFraction, MathRadical,
    MathDelimited, MathMiddle, MathAccent, MathArray, MathError, MathColored, MathSpace, ORD, BIN, REL, OPEN,
    CLOSE, ApproximateMathFont, parse_latex, layout_math

const M = Fugl.Math
const FONT = ApproximateMathFont()

"""The one node a formula holding one thing parses to."""
only_node(source) = (row = parse_latex(source); @assert length(row.items) == 1; row.items[1])

@testset "Math" begin
    @testset "parsing" begin
        @test only_node("x^2") == MathScripts(MathSymbol('x', ORD, :normal), MathSymbol('2', ORD, :normal), nothing)
        both = only_node("x_i^2")
        @test both.sub == MathSymbol('i', ORD, :normal) && both.sup == MathSymbol('2', ORD, :normal)
        @test only_node(raw"\frac{a}{b}") isa MathFraction
        @test only_node(raw"\binom{n}{k}").rule == false
        root = only_node(raw"\sqrt[3]{x}")
        @test root isa MathRadical && root.index == MathRow(M.MathNode[MathSymbol('3', ORD, :normal)])
        delimited = only_node(raw"\left( x \middle| y \right]")
        @test delimited.left == '(' && delimited.right == ']'
        @test any(item -> item isa MathMiddle, delimited.body.items)
        @test only_node(raw"\left. x \right\}").left == '\0'

        # A prime is the font's raised glyph after the base, not a superscript of one.
        prime = only_node("f'^2")
        @test prime isa MathScripts && prime.base == MathRow(M.MathNode[MathSymbol('f', ORD, :normal), MathSymbol('′', ORD, :rm)])

        @test only_node(raw"\sum").limits === :auto
        @test only_node(raw"\sum\nolimits_0^1").base.limits === :nolimits
        @test only_node(raw"\lim").body == MathText("lim", :rm)
        @test only_node(raw"\sin").limits === :nolimits
        @test parse_latex(raw"\text{if } x").items[1] == MathText("if ", :rm)
        @test only_node(raw"\hat{x}") == MathAccent(MathSymbol('x', ORD, :normal), :hat)
        @test only_node(raw"\color{red}{x}") isa MathColored
        @test only_node(raw"\,") == MathSpace(3 / 18)
        @test only_node(raw"\not=") == MathSymbol('≠', REL, :normal)
        @test only_node("-") == MathSymbol('−', BIN, :normal)
        @test only_node(raw"\alpha") == MathSymbol('α', ORD, :normal)
        @test only_node(raw"\Gamma") == MathSymbol('Γ', ORD, :rm)
    end

    @testset "fonts switch the alphabet of what they hold" begin
        bb = only_node(raw"\mathbb{R}")
        @test bb == MathSymbol('R', ORD, :bb)
        @test M.math_alphabet_char('x', :normal) == '𝑥'
        @test M.math_alphabet_char('h', :normal) == 'ℎ'     # Planck's constant: a hole in the block
        @test M.math_alphabet_char('R', :bb) == 'ℝ'
        @test M.math_alphabet_char('α', :normal) == '𝛼'
        @test M.math_alphabet_char('Γ', :normal) == 'Γ'     # Capital Greek stays upright
        @test M.math_alphabet_char('2', :normal) == '2'
        @test M.math_alphabet_char('x', :bf) == '𝐱'
        @test M.math_alphabet_char('L', :cal) == 'ℒ'
    end

    @testset "environments" begin
        pmatrix = only_node(raw"\begin{pmatrix} a & b \\ c & d \end{pmatrix}")
        @test pmatrix isa MathDelimited && pmatrix.left == '(' && pmatrix.right == ')'
        grid = pmatrix.body.items[1]
        @test grid isa MathArray && length(grid.rows) == 2 && length(grid.rows[1]) == 2
        @test only_node(raw"\begin{cases} 1 & x > 0 \\ 0 & \text{else} \end{cases}").left == '{'
        @test only_node(raw"\begin{aligned} a &= b \\ c &= d \end{aligned}").pairs
        @test only_node(raw"\begin{array}{lr} a & b \end{array}").align == [:l, :r]
        # Rows at the top level are the lines of a display, aligned at `&`.
        top = only_node(raw"a &= b \\ c &= d \\")
        @test top isa MathArray && top.pairs && length(top.rows) == 2
        # `\\[len]` is the space under its row, in em (under the last row it changes nothing).
        @test only_node(raw"a &= b \\[6pt] c &= d \\[1em]").row_extra ≈ [0.6, 1.0]
        @test only_node(raw"\begin{pmatrix} a \\[-2mm] b \end{pmatrix}").body.items[1].row_extra[1] ≈ -0.569 atol = 1e-3
        @test only_node(raw"a \\[oops] b").row_extra == [0.0, 0.0]
    end

    @testset "nothing is refused" begin
        @test only_node(raw"\nosuchcommand") == MathError(raw"\nosuchcommand")
        for source in (raw"\frac{1}{", raw"}{x", raw"\left( x", raw"x^", raw"\begin{pmatrix} a & b", raw"\sqrt[",
            raw"\\", raw"&", raw"{{{", raw"\left", raw"x_{_{_}}", "", raw"\color{nocolour}{x}")
            @test parse_latex(source) isa MathRow
            @test layout_math(source, FONT) isa M.MathBox
        end
    end

    @testset "spacing follows the classes" begin
        classes(source) = M.resolve_classes(Union{Nothing,M.AtomClass}[M.atom_class(n) for n in parse_latex(source).items])
        @test classes("a-b") == [ORD, BIN, ORD]
        @test classes("-b") == [ORD, ORD]          # Nothing to operate on: ordinary
        @test classes("(-b)") == [OPEN, ORD, ORD, CLOSE]
        @test classes("a-=b") == [ORD, ORD, REL, ORD]
        width(source) = layout_math(source, FONT; display=false).width
        @test width("a+b") > width("ab") + width("+")   # Medium spaces either side
        @test width("a=b") - width("=") > width("a+b") - width("+")  # Thick beats medium
        @test width("-b") ≈ width("−") + width("b")     # A sign is tight
        # No spaces in scripts but for relations' — none at all for a binary operator there.
        @test width("x^{a+b}") ≈ width("x^{ab+}") atol = 1.0f-4
    end

    @testset "boxes" begin
        x = layout_math("x", FONT)
        frac = layout_math(raw"\frac{x}{y}", FONT)
        @test frac.height > x.height && frac.depth > 0.3
        @test length(frac.rules) == 1
        @test layout_math(raw"\frac{x}{y}", FONT; display=false).height < frac.height
        @test layout_math(raw"\dfrac{x}{y}", FONT; display=false).height ≈ frac.height

        root = layout_math(raw"\sqrt{\frac{x}{y}}", FONT)
        @test root.height > frac.height && root.width > frac.width
        @test length(root.strokes) == 3
        indexed = layout_math(raw"\sqrt[3]{x}", FONT)
        @test length(indexed.glyphs) == 2

        # A delimiter around a tall formula is drawn to its size, and encloses it.
        tall = layout_math(raw"\left( \frac{\frac{a}{b}}{c} \right)", FONT)
        inner = layout_math(raw"\frac{\frac{a}{b}}{c}", FONT)
        @test length(tall.strokes) == 2
        paren_top = minimum(p[2] for p in tall.strokes[1].points)
        paren_bottom = maximum(p[2] for p in tall.strokes[1].points)
        @test paren_top <= -0.9 * inner.height && paren_bottom >= 0.9 * inner.depth
        # Around something short the font's own glyph is used.
        @test isempty(layout_math(raw"\left( x \right)", FONT).strokes)
        @test length(layout_math(raw"\Bigg(", FONT).strokes) == 1

        # Rows of `aligned` as TeX spaces them: short lines a baseline 1.5 em apart (strut and
        # `\jot`); tall ones 0.4 em apart, bottom to top. `\\[len]` adds to either.
        short = layout_math(raw"a &= b \\ c &= d", FONT)
        @test short.height + short.depth ≈ 0.84 + 1.5 + 0.36 atol = 1e-4
        stacked = layout_math(raw"a &= \frac{x}{y} \\ c &= \frac{x}{y}", FONT)
        @test stacked.height + stacked.depth ≈ 2 * (frac.height + frac.depth) + 0.4 atol = 1e-4
        spread = layout_math(raw"a &= b \\[6pt] c &= d", FONT)
        @test (spread.height + spread.depth) - (short.height + short.depth) ≈ 0.6 atol = 1e-4

        # Limits above and below a display sum, beside it in text.
        display_sum = layout_math(raw"\sum_{i=1}^{n}", FONT)
        text_sum = layout_math(raw"\sum_{i=1}^{n}", FONT; display=false)
        @test display_sum.height > text_sum.height && display_sum.width < text_sum.width + 0.5
        sum_glyph = only(filter(g -> g.char == '∑', display_sum.glyphs))
        script_glyphs = filter(g -> g.char != '∑', display_sum.glyphs)
        @test all(g -> g.scale < 1, script_glyphs)
        @test any(g -> g.y < sum_glyph.y - 0.5, script_glyphs) && any(g -> g.y > sum_glyph.y + 0.5, script_glyphs)
        # An integral keeps its limits beside it.
        integral = layout_math(raw"\int_0^1", FONT)
        integral_glyph = only(filter(g -> g.char == '∫', integral.glyphs))
        @test all(g -> g.x > integral_glyph.x, filter(g -> g.char != '∫', integral.glyphs))

        # Rows of a matrix are stacked, its columns side by side.
        matrix = layout_math(raw"\begin{matrix} a & b \\ c & d \end{matrix}", FONT)
        a, b, c = (only(filter(g -> g.char == M.math_alphabet_char(ch, :normal) || g.char == ch, matrix.glyphs)) for ch in "abc")
        @test a.y ≈ b.y && c.y > a.y && b.x > a.x && c.x ≈ a.x

        # Superscripts rise, subscripts drop, both get smaller.
        scripts = layout_math("x_i^2", FONT)
        two = only(filter(g -> g.char == '2', scripts.glyphs))
        i = only(filter(g -> g.char == M.math_alphabet_char('i', :normal), scripts.glyphs))
        @test two.y < 0 && i.y > 0 && two.scale < 1 && i.scale < 1

        accent = layout_math(raw"\hat{x}", FONT)
        @test accent.height > x.height && length(accent.strokes) == 1
        @test only(layout_math(raw"\nosuch", FONT).glyphs[1:1]).error
        @test layout_math(raw"\color{red}{x}", FONT).glyphs[1].color == M.MATH_COLORS["red"]
    end

    @testset "Markdown finds formulas" begin
        spans = Fugl.markdown_math_spans(raw"area $\pi r^2$ of it", identity)
        @test [span.math for span in spans] == [false, true, false]
        @test Fugl.markdown_span_latex(spans[2]) == raw"\pi r^2"
        # Dollars as money, escaped, doubled or spaced are prose.
        for prose in (raw"costs $5 and $6", raw"a \$x\$ b", raw"a $ x $ b", raw"$$x$$ inline")
            @test !any(span -> span.math, Fugl.markdown_math_spans(prose, identity))
        end
        @test only(Fugl.markdown_math_spans(raw"a \$x\$ b", identity)).text == raw"a $x$ b"
        # Not inside code.
        line = Fugl.markdown_inline_spans(raw"`$x$` and $y$", identity)
        @test [(span.code, span.math) for span in line] == [(true, false), (false, false), (false, true)]

        blocks = Fugl.parse_markdown_blocks(Fugl.Markdown(join([
            "Before", raw"$$x^2$$", raw"$$", "a &= b \\\\", raw"c &= d", raw"$$", "```math", raw"\int f", "```", "After",
        ], '\n')))
        @test [typeof(block) for block in blocks] ==
              [Fugl.MarkdownLine, Fugl.MarkdownMathBlock, Fugl.MarkdownMathBlock, Fugl.MarkdownMathBlock, Fugl.MarkdownLine]
        @test blocks[2].latex == "x^2" && blocks[3].latex == "a &= b \\\\\nc &= d" && blocks[4].latex == raw"\int f"
    end

    @testset "a selection copies a formula's source" begin
        view = Fugl.Markdown("Say \$x^2\$.\n\n\$\$y\$\$";
            selection=Fugl.MarkdownSelection(Fugl.MarkdownCaret(1, 0), Fugl.MarkdownCaret(3, 5), true))  # Block 2 is the empty line
        @test Fugl.markdown_selected_text(view) == "Say \$x^2\$.\n\n\$\$y\$\$"
    end

    @testset "labels hold formulas" begin
        @test !Fugl.label_has_math("Frequency [GHz]") && !Fugl.label_has_math(raw"costs $5")
        @test Fugl.label_has_math(raw"Gain $|S_{21}|^2$ [dB]")
        tall_label = raw"$\frac{\partial^2 u}{\partial t^2}$"
        plot(label) = Fugl.Plot(Fugl.AbstractPlotElement[Fugl.LinePlotElement(Float32[0, 1, 0])],
            Fugl.PlotStyle(x_label=label, y_label=label, show_x_label=true, show_y_label=true))

        # Measuring needs a frame's DPI scale: done inside a headless one.
        measured = Ref{Any}(nothing)
        Fugl.render_headless() do
            font = Fugl.get_default_font()
            measured[] = (
                plain=Fugl.label_metrics(font, "Amplitude", 16),
                plain_text_width=Fugl.measure_word_width_cached(font, "Amplitude", 16),
                tall=Fugl.label_metrics(font, tall_label, 16),
                label_height=Fugl.measure(Fugl.MathLabel(raw"x $\alpha$"))[2],
                text_height=Fugl.measure(Fugl.TextLabel("x a"))[2],
                plain_bottom=Fugl.plot_layout(plot("Time"), 400.0f0, 300.0f0)[4],
                tall_bottom=Fugl.plot_layout(plot(tall_label), 400.0f0, 300.0f0)[4],
            )
            Fugl.Empty()
        end
        m = measured[]
        # A plain label measures as text does, so a plot without formulas keeps its layout.
        @test m.plain.width ≈ m.plain_text_width
        @test Fugl.label_height(m.plain) ≈ 1.3f0 * 16
        @test m.label_height ≈ m.text_height
        # A tall formula makes the label taller, and the plot leaves room for it.
        @test Fugl.label_height(m.tall) > Fugl.label_height(m.plain)
        @test m.tall_bottom > m.plain_bottom

        svg = Fugl.render_svg(() -> plot(raw"Frequency $f/f_c$"); width=400.0f0, height=300.0f0)
        @test occursin("Frequency", svg)
        @test Fugl.render_headless(() -> Fugl.Plot3(Fugl.AbstractPlotElement[Fugl.SurfaceElement(rand(Float32, 4, 4))],
            Fugl.Plot3Style(axes_style=Fugl.BoxAxesStyle(x_label=raw"$x_1$", y_label=raw"$\theta$ [rad]")))) === nothing
    end

    @testset "drawn through every backend" begin
        ui() = Fugl.Column([
            Fugl.Formula(raw"x = \frac{-b \pm \sqrt{b^2-4ac}}{2a} \left[ \begin{pmatrix} 1 & 2 \\ 3 & 4 \end{pmatrix} \right]"),
            Fugl.Markdown("Inline \$\\alpha_i\$ and\n\n\$\$\\sum_{k} \\hat{x}_k\$\$"),
        ])
        @test Fugl.render_headless(ui) === nothing
        @test Fugl.render_headless(ui; freetype=false) === nothing
        svg = Fugl.render_svg(ui; width=400.0f0, height=300.0f0)
        @test occursin("<text", svg) && (occursin("<polyline", svg) || occursin("<path", svg))
        @test startswith(String(Fugl.render_pdf(ui; width=400.0f0, height=300.0f0)), "%PDF")
        @test Fugl.measure(Fugl.Formula("x"))[1] < Fugl.measure(Fugl.Formula(raw"x + y"))[1]
    end
end
