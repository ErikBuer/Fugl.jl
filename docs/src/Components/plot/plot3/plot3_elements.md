# Points, Lines and Arrows

```@example Plot3Elements
using Fugl
using Fugl: Point3f
using Main.DocsPalette

t = range(0, 4π, length=200)
helix = [Point3f(cos(s), sin(s), s / 4π) for s in t]

cloud = [Point3f(randn(), randn(), 0.5 + 0.2randn()) .* Point3f(0.4, 0.4, 1) for _ in 1:300]

origins = [Point3f(0, 0, 0), Point3f(0, 0, 0), Point3f(0, 0, 0)]
axes = [Point3f(1, 0, 0), Point3f(0, 1, 0), Point3f(0, 0, 1)]

state = Ref(Plot3State(; axes=BoxAxes(; equal_axes=true)))

function MyApp()
    return Card("Points, Lines and Arrows",
        Plot3(
            [
                Line3Element(helix; width=2.0, color=SECONDARY),
                Scatter3Element(cloud; values=[p[3] for p in cloud]),
                Vector3Element(origins, axes; color=DANGER),
            ],
            demo_plot3_style(),
            state[],
            (s) -> state[] = s
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "plot3_elements.svg", 812, 540);
nothing #hide
```

![Points, Lines and Arrows](plot3_elements.svg)

## Mesh

```@example Plot3Elements
# A torus
n, m = 48, 24
vertices = Point3f[]
for i in 0:n-1, j in 0:m-1
    u, v = 2π * i / n, 2π * j / m
    push!(vertices, Point3f((1 + 0.35cos(v)) * cos(u), (1 + 0.35cos(v)) * sin(u), 0.35sin(v)))
end
index(i, j) = mod(i, n) * m + mod(j, m) + 1
faces = NTuple{3,Int}[]
for i in 0:n-1, j in 0:m-1
    push!(faces, (index(i, j), index(i + 1, j), index(i + 1, j + 1)))
    push!(faces, (index(i, j), index(i + 1, j + 1), index(i, j + 1)))
end

mesh_state = Ref(Plot3State(; axes=BoxAxes(; equal_axes=true)))

function MyApp()
    return Card("Mesh",
        Plot3(
            [Mesh3Element(vertices, faces; color=PRIMARY_LIGHT)],
            demo_plot3_style(),
            mesh_state[],
            (s) -> mesh_state[] = s
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "mesh3.svg", 812, 540);
nothing #hide
```

![Mesh](mesh3.svg)
