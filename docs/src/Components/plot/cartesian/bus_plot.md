# Bus Plot

Values over time, drawn as a logic analyser draws a bus. A value's text is shown where it fits.

```@example BusPlot
using Fugl
using Fugl: BUTT_CAP
using Main.DocsPalette

bytes = [0x7E, 0x03, 0xA5, 0x00, 0xFF, 0x7E]
starts = Float32.(0:8:40)
ends = starts .+ 8
texts = [string(b, base=16, pad=2) for b in bytes]

bits = [(b >> i) & 1 for b in bytes for i in 0:7]
bit_x = Float32[]
bit_y = Float32[]
for (i, bit) in enumerate(bits)
    push!(bit_x, i - 1, i)
    push!(bit_y, bit, bit)
end

function MyApp()
    return Card("Bus Plot",
        Plot([
            BusPlotElement(starts, ends, texts; y_low=1.5, y_high=2.5, color=PRIMARY_LIGHT, text_color=TEXT),
            LinePlotElement(bit_y; x_data=bit_x, line_cap=BUTT_CAP, color=SECONDARY),
        ], demo_plot_style()),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "bus_plot.svg", 812, 290);
nothing #hide
```

![Bus Plot](bus_plot.svg)
