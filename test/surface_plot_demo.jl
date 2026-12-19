using Fugl
using Fugl: Text, IntrinsicColumn, IntrinsicHeight, Plot3, SurfaceElement, Plot3Style, BoxAxesStyle,
    Plot3State

function surface_plot_demo()
    dpi_ref = create_dpi_scaling_ref()

    # z[x, y] — the first index runs along x, as everywhere else in the plot family.
    xs = range(-3, 3, length=64)
    ys = range(-3, 3, length=64)
    data = Float32[sinc(sqrt(x^2 + y^2)) for x in xs, y in ys]

    state = Ref(Plot3State(; cache_id=UInt64(0x5)))
    surface = SurfaceElement(data; x_range=(-3, 3), y_range=(-3, 3), colormap=:viridis)

    function ui()
        plot = Plot3(AbstractPlotElement[surface],
            Plot3Style(; axes_style=BoxAxesStyle(; x_label="x", y_label="y", z_label="sinc r")),
            state[],
            (new_state) -> state[] = new_state)

        return IntrinsicColumn(AbstractView[
            IntrinsicHeight(Text("Drag with the left mouse button to turn the surface")),
            plot
        ])
    end

    Fugl.run(ui; title="Surface plot demo", window_width_points=900, window_height_points=700,
        dpi_scaling=dpi_ref)
end

surface_plot_demo()
