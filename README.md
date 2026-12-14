# Fugl.jl

[![docs badge](https://img.shields.io/badge/docs-latest-blue.svg)](https://erikbuer.github.io/Fugl.jl/dev/)
[![](https://img.shields.io/badge/docs-stable-blue.svg)](https://erikbuer.github.io/Fugl.jl/stable/)

`Fugl.jl` is a functional GUI library written in Julia using OpenGL.

The library is intended to be a simple simple to use with a readable syntax, suitable for making engineering applications.

Fugl has a short distance from component to shader, enabling fast and intuitive user interfaces.

<img width="1080" height="1080" alt="Shot with name and subtitle" src="https://github.com/user-attachments/assets/bfdb3123-1972-4736-b686-2124bbcbd08d" />

The package was developed as the GUI library behind [Buer Systems Designer](https://rf-systems.no/) application.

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
