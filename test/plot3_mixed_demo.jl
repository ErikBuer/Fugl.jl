using Fugl
using Fugl: Text, IntrinsicColumn, IntrinsicHeight, Plot3, SurfaceElement, Scatter3Element,
    Vector3Element, Plot3Style, BoxAxesStyle, Plot3State, AbstractPlotElement, Vec4
using GeometryBasics: Point3f

function plot3_mixed_demo()
    dpi_ref = create_dpi_scaling_ref()

    height(x, y) = 1.6 * exp(-(x^2 + y^2) / 2)

    xs = range(-3, 3, length=56)
    ys = range(-3, 3, length=56)
    data = Float32[height(x, y) for x in xs, y in ys]

    # A ring that dives through the hill rather than clearing it, so the depth order has something
    # to get right.
    ring = Point3f[Point3f(1.6cos(t), 1.6sin(t), 0.9) for t in range(0, 2π, length=48)]

    # Arrows from the floor, one behind the hill and one in front of it.
    origins = Point3f[Point3f(-2.2, -2.2, 0.0), Point3f(2.2, 2.2, 0.0), Point3f(0.0, -2.6, 0.0)]
    vectors = Point3f[Point3f(0.6, 0.6, 1.4), Point3f(-0.6, -0.6, 1.4), Point3f(0.0, 1.0, 1.0)]

    state = Ref(Plot3State(; azimuth=-1.0f0, elevation=0.4f0, cache_id=UInt64(0x55)))

    elements = AbstractPlotElement[
        SurfaceElement(data; x_range=(-3, 3), y_range=(-3, 3), colormap=:viridis, label="Hill"),
        Scatter3Element(ring;
            color=Vec4{Float32}(0.95f0, 0.35f0, 0.35f0, 1.0f0),
            marker_size=9.0f0, label="Ring"),
        Vector3Element(origins, vectors;
            color=Vec4{Float32}(0.95f0, 0.75f0, 0.30f0, 1.0f0),
            width=2.5f0, head_size=12.0f0, label="Arrows"),
    ]

    function ui()
        plot = Plot3(elements,
            Plot3Style(; axes_style=BoxAxesStyle(; x_label="x", y_label="y", z_label="z")),
            state[],
            (new_state) -> state[] = new_state)

        return IntrinsicColumn(AbstractView[
            IntrinsicHeight(Text("Surface, scatter and vectors — one depth order, one draw call")),
            plot
        ])
    end

    Fugl.run(ui; title="3D plot elements demo", window_width_points=950, window_height_points=720,
        dpi_scaling=dpi_ref)
end

plot3_mixed_demo()
