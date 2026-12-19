using Fugl
using Fugl: Text, IntrinsicColumn, IntrinsicHeight, Plot3, SurfaceElement, Vector3Element,
    Plot3Style, BoxAxesStyle, Plot3State, AbstractPlotElement, Vec4
using GeometryBasics: Point3f

function vector3_plot_demo()
    dpi_ref = create_dpi_scaling_ref()

    height(x, y) = exp(-(x^2 + y^2) / 4) * cos(x)

    # z[x, y] — the first index runs along x, as everywhere else in the plot family.
    xs = range(-3, 3, length=64)
    ys = range(-3, 3, length=64)
    data = Float32[height(x, y) for x in xs, y in ys]
    surface = SurfaceElement(data; x_range=(-3, 3), y_range=(-3, 3), colormap=:viridis)

    # One normal per sample of a coarse grid. The normal of z = f(x, y) is (−∂f/∂x, −∂f/∂y, 1)
    # normalized; a central difference is accurate enough for a picture of one.
    step = 0.4
    origins = Point3f[]
    vectors = Point3f[]
    for x in range(-2.6, 2.6, length=9), y in range(-2.6, 2.6, length=9)
        dx = (height(x + step / 2, y) - height(x - step / 2, y)) / step
        dy = (height(x, y + step / 2) - height(x, y - step / 2)) / step
        norm = sqrt(dx^2 + dy^2 + 1)
        push!(origins, Point3f(x, y, height(x, y)))
        push!(vectors, Point3f(-dx / norm, -dy / norm, 1 / norm))
    end

    state = Ref(Plot3State(; azimuth=-1.0f0, elevation=0.45f0, cache_id=UInt64(0x54)))

    elements = AbstractPlotElement[
        surface,
        Vector3Element(origins, vectors;
            # Unit normals over axes spanning 6: long enough to read, short enough that the field
            # stays a field rather than a thicket.
            scale=0.7f0,
            color=Vec4{Float32}(0.98f0, 0.72f0, 0.25f0, 1.0f0),
            width=2.0f0, head_size=9.0f0, label="normals"),
    ]

    function ui()
        plot = Plot3(elements,
            Plot3Style(; axes_style=BoxAxesStyle(; x_label="x", y_label="y", z_label="z")),
            state[],
            (new_state) -> state[] = new_state)

        return IntrinsicColumn(AbstractView[
            IntrinsicHeight(Text("Surface normals — those on the far slope hidden by the relief")),
            plot
        ])
    end

    Fugl.run(ui; title="3D vector field demo", window_width_points=900, window_height_points=700,
        dpi_scaling=dpi_ref)
end

vector3_plot_demo()
