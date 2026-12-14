# Pill

```@example Pill
using Fugl
using Fugl: Pills, Pill
using Main.DocsPalette

pill(label) = Pill(label; style=demo_button(padding=6.0f0, corner_radius=999.0f0), text_style=demo_text())

function MyApp()
    Container(
        Pills(["DSP", "Radar", "Antennas", "Filters", "Modulation", "Plots", "Julia"]; pill_builder=pill),
        style=demo_page()
    )
end

screenshot(MyApp, "pills.svg", 400, 120);
nothing #hide
```

![Pills](pills.svg)
