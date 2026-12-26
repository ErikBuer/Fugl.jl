# Mesh

A 2D triangle mesh: `Point2f` vertices and faces, each three 1-based indices into them.
Color it by a value per vertex, a value per triangle, or in one color.

```@example Mesh
using Fugl
using Fugl: Point2f
using Main.DocsPalette

# A ring, triangulated
radii = range(1, 2, length=7)
angles = range(0, 2π, length=37)[1:36]
vertices = [Point2f(r * cos(a), r * sin(a)) for a in angles for r in radii]
index(i, j) = (mod(i, 36)) * 7 + j
faces = NTuple{3,Int}[]
for i in 0:35, j in 1:6
    push!(faces, (index(i, j), index(i, j + 1), index(i + 1, j + 1)))
    push!(faces, (index(i, j), index(i + 1, j + 1), index(i + 1, j)))
end

field(p) = p[1] * p[2]
center(face) = sum(vertices[i] for i in face) / 3

smooth = MeshPlotElement(vertices, faces; vertex_values=field.(vertices))
flat = MeshPlotElement(vertices, faces; face_values=field.(center.(faces)), colormap=:plasma, show_edges=true)
wireframe = MeshPlotElement(vertices, faces; color=with_alpha(PRIMARY, 0.0), show_edges=true, edge_color=PRIMARY_LIGHT)

mesh_card(title, mesh) = Card(title, Plot([mesh], demo_plot_style()), style=demo_card(), title_style=demo_title())

function MyApp()
    return Row([
        mesh_card("Per vertex", smooth),
        mesh_card("Per triangle", flat),
        mesh_card("Wireframe", wireframe),
    ])
end

screenshot(MyApp, "mesh.png", 1100, 400);
nothing #hide
```

![Mesh](mesh.png)
