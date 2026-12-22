# Running Applications

## run() vs screenshot()

Fugl provides two ways to execute your UI functions:

- **`run()`** - Opens an interactive window
- **`screenshot()`** - Captures a static image

## Interactive Applications

Use `run()` to create interactive applications with real-time user input.

```julia
using Fugl

button_state = Ref(false)

function MyApp()
    Card(
        "Interactive Demo",
        CheckBox(
            button_state[];
            label="Click me!",
            on_change=(value) -> button_state[] = value
        )
    )
end

# Launch interactive window
Fugl.run(MyApp, title="My App", window_width_points=400, window_height_points=300)
```

### run() Options

```julia
run(ui_function;
    title="Fugl",                    # Window title
    window_width_points=1920,            # Initial window width
    window_height_points=1080,           # Initial window height
    fps_overlay=false,               # Show FPS counter
)
```

## Closing the Window from the UI

`run()` blocks until its window closes. A button or shortcut closes it with `close_window!()`.

``` @example CloseWindowExample
using Fugl
using Main.DocsPalette

name_state = Ref(EditorState("Ada Lovelace"))
email_state = Ref(EditorState("ada@example.com"))
done_interaction = Ref(InteractionState())  # A button clicks only with an interaction state

function MyApp()
    Container(
        IntrinsicColumn([
            Card("Name",
                TextField(name_state[]; style=demo_text_field(),
                    on_state_change=(s) -> name_state[] = s),
                style=demo_card(), title_style=demo_title()),
            Card("Email",
                TextField(email_state[]; style=demo_text_field(),
                    on_state_change=(s) -> email_state[] = s),
                style=demo_card(), title_style=demo_title()),
            TextButton("Done";
                on_click=close_window!,
                text_style=demo_text(size_points=14),
                container_style=demo_button(),
                hover_style=demo_button_hover(),
                pressed_style=demo_button_pressed(),
                interaction_state=done_interaction[],
                on_interaction_state_change=(s) -> done_interaction[] = s),
        ], spacing=10.0),
        style=demo_page()
    )
end

screenshot(MyApp, "closeWindowForm.svg", 420, 300);
nothing #hide
```

![Form with a Done button](closeWindowForm.svg)

Run it, and read the values once `run` returns:

```julia
Fugl.run(MyApp, title="Form", window_width_points=420, window_height_points=300)

# The window is closed; Julia and the state are still here.
println("Name:  ", name_state[].text)
println("Email: ", email_state[].text)
```

A keyboard shortcut works the same way, through a [`KeyListener`](@ref):

```julia
KeyListener(MyApp(), Fugl.GLFW.KEY_ESCAPE, close_window!)
```

The window's own close button works as before. `test/close_window_demo.jl` is a runnable
version of this example, with a Cancel button as well.

## Documentation Screenshots

Use `screenshot()` for documentation and static image generation.

```julia
function MyApp()
    Card("Documentation Example",
         TextLabel("This creates an SVG file"))
end

# Generate static image
screenshot(MyApp, "output.svg", 400, 300)
```

### screenshot() Options

```julia
screenshot(ui_function, filename, width, height)
# ui_function: Function that returns AbstractView
# filename: Output file path; its extension picks the backend
# width: Image width in points
# height: Image height in points
```

**The extension picks the backend.** `.svg` renders through `SVGBackend` and `.pdf` through
`PDFBackend`; any other extension is rasterized through `GLBackend`.

Backend can also be explicitly called.

```julia
screenshot(Fugl.GLBackend, MyApp, "output.svg", 400, 300)
```

## Font Configuration for Compiled Applications

When compiling applications with `juliac`, you may need to configure the font path to match your deployment environment.

### Setting a Custom Default Font

Override the default font path before any text components are created:

```julia
using Fugl

# Set custom font path for your application
Fugl.DEFAULT_FONT_PATH[] = joinpath(@__DIR__, "assets", "MyFont.ttf")

# Explicitly load the font (optional - will be loaded automatically on first use)
Fugl.load_default_font!()

function MyApp()
    Container(
        TextLabel("Hello World")  # Uses the custom default font
    )
end

Fugl.run(MyApp)
```

### Using Multiple Fonts

Load additional fonts and use them in specific text components:

```julia
using Fugl

# Load custom fonts with explicit cache keys
Fugl.get_font_by_path(:title_font, "/path/to/TitleFont.ttf")
Fugl.get_font_by_path(:body_font, "/path/to/BodyFont.ttf")

# Create styles with different font cache keys
title_style = TextStyle(font_cache_key=:title_font, size_points=32)
body_style = TextStyle(font_cache_key=:body_font, size_points=16)

function MyApp()
    Column(
        Fugl.TextLabel("Title"; style=title_style),
        Fugl.TextLabel("Body text"; style=body_style),
    )
end
```