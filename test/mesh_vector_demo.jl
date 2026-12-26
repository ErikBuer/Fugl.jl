# A 2D mesh and a vector field in one plot: the ideal flow past a cylinder. The mesh is coloured by
# pressure, the arrows are the velocity. Scroll to zoom, drag to pan, click the legend to hide either.
#
#   julia --project test/mesh_vector_demo.jl
using Fugl
using Fugl: Point2f, Vec4f

# The look of the examples in the docs.
include(joinpath(@__DIR__, "..", "docs", "src", "palette.jl"))
using .DocsPalette

const HALF_WIDTH = 3.0
const HALF_HEIGHT = 2.0

"""
Velocity of ideal flow from the left, of speed 1, past a cylinder of radius 1 at the origin.
"""
function velocity(p)
    r2 = p[1]^2 + p[2]^2
    return Point2f(1 - (p[1]^2 - p[2]^2) / r2^2, -2 * p[1] * p[2] / r2^2)
end

"""
Pressure coefficient, by Bernoulli: 1 where the flow stands still, -3 at the cylinder's top and bottom.
"""
pressure(p) = 1 - sum(abs2, velocity(p))

"""
Triangles between the cylinder and the rectangle around it, finer toward the cylinder.
"""
function cylinder_mesh(; step=0.2, layers=14)
    xs = (-HALF_WIDTH):step:HALF_WIDTH
    ys = (-HALF_HEIGHT):step:HALF_HEIGHT
    # Once around the rectangle, each corner once.
    outer = vcat([(x, -HALF_HEIGHT) for x in xs[1:(end-1)]], [(HALF_WIDTH, y) for y in ys[1:(end-1)]],
        [(x, HALF_HEIGHT) for x in reverse(xs)[1:(end-1)]], [(-HALF_WIDTH, y) for y in reverse(ys)[1:(end-1)]])

    vertices = Point2f[]
    for (x, y) in outer, layer in 0:layers
        toward_edge = (layer / layers)^1.6
        inner = (x, y) ./ hypot(x, y)
        push!(vertices, Point2f((inner .+ toward_edge .* ((x, y) .- inner))...))
    end

    index(spoke, layer) = mod(spoke, length(outer)) * (layers + 1) + layer + 1
    faces = NTuple{3,Int32}[]
    for spoke in 0:(length(outer)-1), layer in 0:(layers-1)
        a, b = index(spoke, layer), index(spoke, layer + 1)
        c, d = index(spoke + 1, layer + 1), index(spoke + 1, layer)
        push!(faces, (a, b, c), (a, c, d))
    end
    return vertices, faces
end

vertices, faces = cylinder_mesh()
origins = [Point2f(x, y) for x in -2.8:0.35:2.8 for y in -1.75:0.35:1.75 if hypot(x, y) > 1.1]

# The mesh first, so the arrows are drawn over it.
elements = Ref(AbstractPlotElement[
    MeshPlotElement(vertices, faces; vertex_values=pressure.(vertices), colormap=:viridis,
        show_edges=true, edge_color=Vec4f(0, 0, 0, 0.2), label="Pressure"),
    VectorPlotElement(origins, velocity.(origins); scale=0.2, color=TEXT, label="Velocity"),
])
plot_state = Ref(PlotState())

function toggle_element(index)
    changed = copy(elements[])
    changed[index] = toggle_mute(changed[index])
    elements[] = changed
end

function app()
    colorbar = VerticalColorbar(elements[][1])
    return Card("Flow past a cylinder",
        IntrinsicRow([
            Plot(elements[], demo_plot_style(; x_label="x / radius", y_label="y / radius", show_x_label=true, show_y_label=true), plot_state[],
                state -> plot_state[] = state),
            FixedWidth(Plot([colorbar], demo_plot_style(; show_x_ticks=false, show_x_tick_labels=false,
                show_right_axis=true, show_top_axis=true, show_grid=false,
                x_label="Pressure", show_x_label=true)), 110.0f0),
            FixedWidth(Legend(elements[]; text_style=demo_text(size_points=13),
                on_click=toggle_element), 130.0f0),
        ]);
        style=demo_card(),
        title_style=demo_title())
end

Fugl.run(app; title="Mesh and vectors", window_width_points=1100, window_height_points=640)