# Fugl.jl

[![docs badge latest](https://img.shields.io/badge/docs-latest-blue.svg)](https://erikbuer.github.io/Fugl.jl/dev/)

[![docs badge stable/release](https://img.shields.io/badge/docs-stable-blue.svg)](https://erikbuer.github.io/Fugl.jl/stable/)

`Fugl.jl` is a functional, immediate-mode GUI library written in Julia using OpenGL.
It only draws new frames on events, enabling fast response and low resource use.

The library is intended to be simple to use, with a readable syntax, suitable for making engineering applications.

Fugl has a short distance from component to shader, enabling fast and intuitive user interfaces.

The package has an SVG, PDF and GL backend enabling export funcitonality, report generation etc. The backends can be called for exports while running the GUI.

![Demo](<docs/src/assets/highlight_demo.svg>)

![Demo](<docs/src/assets/highlight_code_demo.svg>)

The package was developed as the GUI library behind [Buer Systems Designer](https://rf-systems.no/).

![Buer Systems Designer](<docs/src/assets/Filter Syntheseizer.svg>)

## Simple Functional API

```julia
using Fugl

function MyApp()
    Container(
        Row(
            Container(),
            Container(),
            Container(),
        )
    )
end

# Run the GUI:
Fugl.run(MyApp, title="Fugl Demo", window_width_points=812, window_height_points=300)
```
