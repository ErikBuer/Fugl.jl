# DropArea

`DropArea` wraps any component and calls a callback when files are dragged and dropped onto it.
The callback receives a `Vector{String}` of absolute file paths. Only drops whose cursor position falls inside the component bounds are forwarded.

## Basic Example

``` @example DropAreaBasic
using Fugl
using Main.DocsPalette

dropped = Ref(String[])

function MyApp()
    message = isempty(dropped[]) ?
        "Drop files here" :
        join(basename.(dropped[]), ", ")

    content = Container(
        Fugl.TextLabel(message, style=demo_text(size_points=14)),
        style=demo_card(border_width=2.0f0, padding=24.0f0, corner_radius=10.0f0)
    )

    area = DropArea(content) do paths
        dropped[] = copy(paths)
    end
    Container(area, style=demo_page())
end

screenshot(MyApp, "drop_area_basic.svg", 400, 180);
nothing #hide
```

![DropArea Basic](drop_area_basic.svg)
