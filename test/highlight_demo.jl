using Fugl
using Fugl: Point3f, Point2f, LinePlotElement, XAreaElement, SOLID, DASH, DOT, CIRCLE

# The docs examples' palette, so this looks like the docs.
include(joinpath(@__DIR__, "..", "docs", "src", "palette.jl"))
using .DocsPalette

# --- Left: Markdown (docs/src/Components/markdown.md) ---

const ASSETS = joinpath(@__DIR__, "images")

markdown_text = """
# Heading

A paragraph with **bold**, *italic*, `inline code` and a [[https://example.com/fugl|link]].

- A list
- of items

![Julia logo](julia_logo_small.png)
"""

# --- Middle: sliders (docs/src/Components/slider.md) ---

continuous_state = Ref(SliderState(0.5, 0.0, 1.0))
discrete_state = Ref(SliderState(50, 0, 100))
stepped_state = Ref(SliderState(0.2, 0.0, 1.0))

slider_style = demo_slider()
focused_slider_style = demo_slider(border_width=1.5f0, fill_color=with_alpha(PRIMARY_LIGHT, 0.8), marker_color=TEXT)
dragging_slider_style = demo_slider(border_color=PRIMARY_LIGHT, border_width=2.0f0,
    fill_color=with_alpha(PRIMARY_LIGHT, 0.8), marker_color=TEXT)

value_style = demo_muted_text(size_points=13)

function slider_section(title, slider, value_text)
    IntrinsicColumn([
        IntrinsicHeight(TextLabel(title; style=demo_text(size_points=14), horizontal_align=:left)),
        slider,
        IntrinsicHeight(TextLabel(value_text; style=value_style, horizontal_align=:left)),
    ], spacing=6.0)
end

function SliderPanel()
    IntrinsicColumn([
        slider_section("Continuous",
            HorizontalSlider(continuous_state[];
                style=slider_style,
                focused_style=focused_slider_style,
                dragging_style=dragging_slider_style,
                on_state_change=(s) -> continuous_state[] = s),
            "Value: $(round(continuous_state[].value, digits=3))"),
        slider_section("Discrete steps (10 steps)",
            HorizontalSlider(discrete_state[];
                steps=11,  # 11 positions = 10 intervals
                style=slider_style,
                focused_style=focused_slider_style,
                dragging_style=dragging_slider_style,
                on_state_change=(s) -> discrete_state[] = s),
            "Value: $(Int(discrete_state[].value))"),
        slider_section("Fixed step size (0.1)",
            HorizontalSlider(stepped_state[];
                steps=0.1,
                style=slider_style,
                focused_style=focused_slider_style,
                dragging_style=dragging_slider_style,
                on_state_change=(s) -> stepped_state[] = s),
            "Value: $(round(stepped_state[].value, digits=1))"),
    ], spacing=16.0)
end

# --- Right: points, lines and arrows (docs/src/Components/plot/surface/plot3_elements.md) ---

t = range(0, 4π, length=200)
helix = [Point3f(cos(s), sin(s), s / 4π) for s in t]

cloud = [Point3f(randn(), randn(), 0.5 + 0.2randn()) .* Point3f(0.4, 0.4, 1) for _ in 1:300]

origins = [Point3f(0, 0, 0), Point3f(0, 0, 0), Point3f(0, 0, 0)]
arrow_axes = [Point3f(1, 0, 0), Point3f(0, 1, 0), Point3f(0, 0, 1)]

plot_state = Ref(Plot3State(; axes=BoxAxes(; equal_axes=true)))

Plot3Panel() = Plot3(
    [
        Line3Element(helix; width=2.0, color=SECONDARY),
        Scatter3Element(cloud; values=[p[3] for p in cloud]),
        Vector3Element(origins, arrow_axes; color=DANGER),
    ],
    demo_plot3_style(),
    plot_state[],
    (s) -> plot_state[] = s
)

# --- Below: a line plot (docs/src/Components/plot/cartesian/line_plot.md) and its settings ---

x_data = collect(0.0:0.1:10.0)

struct LineSettings
    name::String
    y_data::Vector{Float64}
    style::Base.RefValue{DropdownState}
    color::Base.RefValue{ColorFieldState}
    width_text::Base.RefValue{EditorState}  # What the width field shows
    width::Base.RefValue{Float64}           # Its last value that parsed, used by the plot
end

line_settings(name, y_data, pattern, color, width) = LineSettings(name, y_data,
    Ref(DropdownState(Fugl.line_pattern_names(); selected_index=Fugl.line_pattern_index(pattern))),
    Ref(ColorFieldState(color)),
    Ref(EditorState(string(width))),
    Ref(width))

lines = [
    line_settings("sin(x)", sin.(x_data), SOLID, PRIMARY_LIGHT, 3.0),
    line_settings("cos(x)", cos.(x_data), DASH, DANGER, 2.5),
    line_settings("0.5 sin(2x)", sin.(x_data .* 2) .* 0.5, DOT, PRIMARY, 2.0),
]

line_plot_state = Ref(PlotState())

line_pattern(line::LineSettings) = Fugl.line_pattern_values()[line.style[].selected_index]

line_element(line::LineSettings) = LinePlotElement(line.y_data; x_data=x_data,
    color=current_color(line.color[]),
    width=Float32(line.width[]),
    line_style=line_pattern(line),
    label=line.name)

# A band marking x from 6 to 8, first so it lies behind the lines.
window_band = XAreaElement(6.0, 8.0; color=with_alpha(PRIMARY_LIGHT, 0.15), label="Window")

# The sine's first peak, marked and named.
peak_marker = ScatterPlotElement(Float32[1]; x_data=Float32[π/2],
    marker_type=CIRCLE, fill_color=SECONDARY, border_color=SECONDARY)
peak_label = PlotTextElement(π / 2, 1, "Peak"; anchor_x=:left, offset=Point2f(10, 0), color=TEXT)

function LinePlot()
    Plot(
        AbstractPlotElement[window_band, (line_element(line) for line in lines)..., peak_marker, peak_label],
        demo_plot_style(
            background_color=SURFACE,
            grid_color=BORDER,
            axis_color=TEXT,
            show_grid=true,
            x_label="Time (seconds)",
            y_label="Amplitude",
            show_x_label=true,
            show_y_label=true,
        ),
        line_plot_state[],
        (s) -> line_plot_state[] = s
    )
end

# One line's settings on one row: style, colour (a swatch opening the picker), width in points.
function line_controls(line::LineSettings)
    IntrinsicColumn([
        IntrinsicHeight(TextLabel(line.name; style=demo_text(size_points=14), horizontal_align=:left)),
        IntrinsicHeight(IntrinsicRow([
            Dropdown(line.style[]; style=demo_dropdown(), on_state_change=(s) -> line.style[] = s),
            IntrinsicWidth(ColorField(line.color[];
                show_hex=false,
                style=demo_color_field(),
                picker_style=demo_color_picker(),
                on_state_change=(s) -> line.color[] = s)),
            # Parsed when it loses focus; only a positive width is taken.
            NumberField(line.width_text[];
                style=demo_text_field(),
                on_state_change=(s) -> line.width_text[] = s,
                on_change=(w) -> (w > 0 && (line.width[] = w); nothing)),
        ], spacing=10.0)),
    ], spacing=6.0)
end

SettingsPanel() = IntrinsicColumn([line_controls(line) for line in lines], spacing=18.0)

# What the export buttons write: the plot alone, at this size, into the working directory.
const EXPORT_WIDTH = 900
const EXPORT_HEIGHT = 450
export_view() = Container(LinePlot(), style=demo_page(corner_radius=0.0f0, border_width=0.0f0))
export_message = Ref("")

function export_plot(format)
    path = abspath("fugl_plot.$format")
    if format == "pdf"
        save_pdf(path, export_view; width=Float32(EXPORT_WIDTH), height=Float32(EXPORT_HEIGHT))
    elseif format == "svg"
        save_svg(path, export_view; width=Float32(EXPORT_WIDTH), height=Float32(EXPORT_HEIGHT))
    else
        png = render_png(export_view; width=EXPORT_WIDTH, height=EXPORT_HEIGHT)
        png === nothing && (export_message[]="PNG needs a window to render in"; return)
        write(path, png)
    end
    export_message[] = "Saved $path"
    println(export_message[])
end

# A button clicks only with an interaction state: the press and the release are separate frames.
export_formats = ["pdf", "png", "svg"]
export_interactions = Dict(f => Ref(InteractionState()) for f in export_formats)

export_button(format) = TextButton("Export to $(uppercase(format))";
    on_click=() -> export_plot(format),
    text_style=demo_text(size_points=14),
    container_style=demo_button(),
    hover_style=demo_button_hover(),
    pressed_style=demo_button_pressed(),
    interaction_state=export_interactions[format][],
    on_interaction_state_change=(s) -> export_interactions[format][] = s)

# The plot takes the height the buttons leave.
function PlotPanel()
    IntrinsicColumn([
        LinePlot(),
        IntrinsicHeight(IntrinsicRow([
            [export_button(f) for f in export_formats]...,
            TextLabel(export_message[]; style=value_style, horizontal_align=:left),
        ], spacing=10.0)),
    ], spacing=10.0)
end

# --- All of it ---

panel(title, content) = Card(title, content; style=demo_card(), title_style=demo_title())

function MyApp()
    Container(
        Column([
            FlexibleHeight(Row([
                panel("Markdown", Markdown(markdown_text; style=demo_markdown(), base_directory=ASSETS)),
                panel("Sliders", SliderPanel()),
                panel("Points, Lines and Arrows", Plot3Panel()),
            ], spacing=20.0); weight=1.5),
            FlexibleHeight(Row([
                panel("Line Settings", SettingsPanel()),
                FlexibleWidth(panel("Line Plot", PlotPanel()); weight=2),
            ], spacing=20.0); weight=1.15),
        ], spacing=20.0),
        style=demo_page()
    )
end

# Save a picture of it instead of opening a window:
screenshot(MyApp, "highlight_demo.svg", 1500, 760)

#Fugl.run(MyApp, title="Fugl Highlights", window_width_points=1500, window_height_points=760)
