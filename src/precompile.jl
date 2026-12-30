using PrecompileTools: @setup_workload, @compile_workload

"""
    component_zoo()::AbstractView

A view tree holding one of most component types. Nothing here is meant to look good — it exists
so that the layout, text-shaping and drawing code of each component actually runs, both in the
precompile workload below and in `test/test_headless.jl`.
"""
function component_zoo()::AbstractView
    plot_x = Float32[0.0, 1.0, 2.0, 3.0]
    plot_y = Float32[0.0, 1.0, 0.5, 1.5]
    surface_z = Float32[sin(x / 2) * cos(y / 2) for x in 1:6, y in 1:6]
    # Over half a sphere and in absolute units with a positive peak — the two cases the pattern
    # plot's scale and its angular clipping have to handle.
    pattern_values = Float32[12 + 20 * log10(max(abs(cos(theta)), 1.0f-3))
                             for theta in range(0, π / 2, length=9), _ in range(0, 2π, length=13)]
    lines = AbstractPlotElement[LinePlotElement(plot_y; x_data=plot_x, label="a line"),
        ScatterPlotElement(plot_x; x_data=plot_x, label="points")]
    files = TreeNode("project"; children=[TreeNode("src"; children=[TreeNode("main.jl"; is_folder=false)]),
        TreeNode("README.md"; is_folder=false)])

    controls = IntrinsicColumn(AnyView[
        TextLabel("Heading", style=TextStyle(size_points=20)),
        HLine(),
        TextLabel("Wrapped body text that is long enough to need more than a single line."),
        Markdown("# Title\n\nSome *emphasis* and `code`.\n"),
        # Mathematics: inline and displayed, and a formula of its own — the parser, the box layout
        # and every kind of stroke (radical, stretched brackets, accents, a fraction's bar).
        Markdown("Inline \$x^2 + \\frac{a}{b}\$ math.\n\n\$\$\\sum_{k=1}^{n} \\sqrt[3]{x_k}\$\$\n"),
        Formula(raw"\left( \begin{bmatrix} a & b \\ c & d \end{bmatrix} \right) \hat{x} \vec{v} \overbrace{ab}^{2} \unknown"),
        CheckBox(true; label="Checked"),
        CheckBox(false; label="Unchecked"),
        HorizontalSlider(SliderState(0.4f0, 0.0f0, 1.0f0)),
        FixedHeight(VerticalSlider(SliderState(0.6f0, 0.0f0, 1.0f0); steps=5), 80.0f0),
        Row(AnyView[RotarySlider(RotarySliderState(0.7f0, 0.0f0, 1.0f0)), RotarySlider(RotarySliderState(Int, -20, -50, 50; default_value=0); bipolar=true, steps=11)]),
        Spinner(),
        CursorSpinner(TextLabel("busy"); active=true),
        TextButton("Press me"),
        # A field judged as it is typed, under shortcuts: what checks that both trim.
        KeyListener(TextField(EditorState("editable text"); invalid_style=TextBoxStyle(border_width=2.0f0),
                is_valid=text -> !isempty(text)),
            [KeyBinding(GLFW.KEY_A, () -> nothing), KeyBinding(GLFW.KEY_S, GLFW.MOD_CONTROL, () -> nothing)]),
        NumberField(EditorState("1.25")),
        NumberField(EditorState("2.5"), Float32),
        Dropdown(DropdownState(["alpha", "beta", "gamma"]; selected_index=1)),
        FixedHeight(TextBox(EditorState("A text box\nof two lines")), 60.0f0),
        # Highlighted code.
        FixedHeight(CodeEditor(EditorState("function f(x)\n    # twice x\n    return 2x\nend")), 90.0f0),
        Tree(TreeState(files; open_folders=Set(["project", "src"]))),
    ])

    content = IntrinsicColumn(AnyView[
        Card("A card", TextLabel("card body")),
        Table(["first", "second"], [["r1c1", "r1c2"], ["r2c1", "r2c2"]]),
        Tabs([("one", TextLabel("tab one")), ("two", TextLabel("tab two"))]),
        Rotate(TextLabel("rotated"); rotation_degrees=90.0f0),
        # Hover callbacks, handed an element's index or `nothing`: a union argument (`UnionArgument`).
        FixedHeight(Plot(lines; on_element_hover=index -> nothing), 120.0f0),
        Legend(lines; on_element_hover=index -> nothing),
        # A bus, whose text is placed per frame by what fits between its crossings.
        FixedHeight(Plot(AbstractPlotElement[BusPlotElement([0, 8, 16], [8, 16, 24], ["7E", "A5", "0F"])]), 60.0f0),
        # Boxes, each its own colour.
        FixedHeight(Plot(AbstractPlotElement[RectanglesPlotElement([0, 2], [1, 3], [0, 1], [1, 2],
            [Vec4f(0.3, 0.6, 0.9, 1), Vec4f(0.9, 0.5, 0.2, 1)])]), 60.0f0),
        # A triangle mesh, coloured by value and with its edges.
        FixedHeight(Plot(AbstractPlotElement[MeshPlotElement(Point2f[(0, 0), (1, 0), (1, 1), (0, 1)],
            [(1, 2, 3), (1, 3, 4)]; vertex_values=Float32[0, 1, 2, 1], show_edges=true)]), 60.0f0),
        # Arrows, coloured by their length.
        FixedHeight(Plot(AbstractPlotElement[VectorPlotElement(Point2f[(0, 0), (1, 0)], Point2f[(1, 1), (0, 2)];
            color_by_magnitude=true)]), 60.0f0),
        # A tiny surface, so the 3D path — the projection, the facet sort and the batched mesh —
        # is compiled and exercised by every backend the zoo is rendered through.
        FixedHeight(Plot3(AbstractPlotElement[SurfaceElement(surface_z)]), 120.0f0),
        # The other half of the 3D family: the same projection and mesh over a polar quantity, with
        # its own culling and graticule to compile and exercise.
        FixedHeight(SphericalPlot(AbstractPlotElement[PatternElement(pattern_values; theta_range=(0, π / 2))],
                spherical_style(; label="dBi")), 120.0f0),
        FixedHeight(Row(AnyView[
                PolarPlot(AbstractPlotElement[PolarLine(Float32[1, 2, 1.5, 2.5], Float32[0, π / 2, π, 3π / 2])];
                    on_element_hover=index -> nothing),
                SmithPlot([SmithTrace([0.2, 0.4, 0.1], [0.1, -0.3, 0.5]; label="S11")]),
            ]), 160.0f0),
    ])

    body = Row(AnyView[
        VerticalScrollArea(controls),
        VLine(),
        Container(content),
    ])

    zoo = Container(IntrinsicColumn(AnyView[TextLabel("Fugl component zoo"), body]))
    # Over everything, as a dialog is: its frame, title bar, close button and content.
    return Dialog(zoo, TextLabel("dialog body"); title="A dialog", child_width=220.0f0, child_height=120.0f0)
end

@setup_workload begin
    @compile_workload begin
        try
            # Both tiers: real font metrics (what `using Fugl` will do) and stub metrics (all
            # JuliaC image generation is allowed to do, since it never runs FreeType's __init__).
            render_headless(component_zoo)
            render_headless(component_zoo; freetype=false)
        catch
            # A workload that cannot run leaves its methods to be compiled on first use, which is
            # nothing to report: it was a debug record, and the log has no debug level.
        finally
            # Font faces hold FreeType pointers and the glyph atlas holds a 64 MB matrix. Neither
            # may end up serialized in the package image. `render_headless`'s `with_backend`
            # restores `CURRENT_BACKEND` to `GLBackend` (the default) once it returns, so without
            # this wrapper `reset_all_caches!` would issue real GL cleanup calls with no context
            # current — harmless on some platforms, a hard segfault on others (e.g. macOS).
            with_backend(NullBackend()) do
                reset_all_caches!()
            end
        end
    end
end
