using Fugl
using Fugl: Text, IntrinsicColumn, IntrinsicHeight, Plot3, Scatter3Element, Plot3Style, BoxAxesStyle,
    Plot3State, AbstractPlotElement, Vec4
using GeometryBasics: Point3f

function scatter3_plot_demo()
    dpi_ref = create_dpi_scaling_ref()

    # A helix, flat-coloured: a shape you can check the depth order against by eye, because you
    # know which turn of it is nearer.
    turns = range(0, 6π, length=160)
    helix = Point3f[Point3f(cos(t), sin(t), t / (6π) * 2 - 1) for t in turns]

    # A shell of points coloured by their distance from the origin — the colormapped case.
    shell = Point3f[]
    values = Float32[]
    for i in 1:400
        θ = π * rand()
        ϕ = 2π * rand()
        r = 0.55 + 0.35 * rand()
        push!(shell, Point3f(r * sin(θ) * cos(ϕ), r * sin(θ) * sin(ϕ), r * cos(θ)))
        push!(values, Float32(r))
    end

    state = Ref(Plot3State(; azimuth=-0.9f0, elevation=0.4f0, cache_id=UInt64(0x53)))

    clouds = AbstractPlotElement[
        Scatter3Element(helix;
            color=Vec4{Float32}(0.95f0, 0.45f0, 0.35f0, 1.0f0),
            marker_size=8.0f0, label="Helix"),
        Scatter3Element(shell; values=values, colormap=:viridis,
            marker_size=5.0f0, label="Shell"),
    ]

    function ui()
        plot = Plot3(clouds,
            Plot3Style(; axes_style=BoxAxesStyle(; x_label="x", y_label="y", z_label="z")),
            state[],
            (new_state) -> state[] = new_state)

        return IntrinsicColumn(AbstractView[
            IntrinsicHeight(Text("Two clouds, depth-sorted against each other point by point")),
            plot
        ])
    end

    Fugl.run(ui; title="3D scatter demo", window_width_points=900, window_height_points=700,
        dpi_scaling=dpi_ref)
end

scatter3_plot_demo()
