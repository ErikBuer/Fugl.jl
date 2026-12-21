"""
Where a turn began: the cursor it was pressed at, and the camera it was pressed from.

A rotate drag is computed from this every frame — total cursor travel against the camera the press
started from — rather than by adding each frame's little delta to the current camera. The two are
the same arithmetic on paper and not at all the same in a UI: the accumulating form re-reads and
re-writes the value it is integrating, so every rounding of a Float32 angle stays in it, and a
"still" hand that trembles by a pixel a frame walks the picture. `PlotState`'s pan anchors itself
for the same reason.

A pan is anchored the same way: `mode` says which the press began (`:orbit` or `:pan`), and
`target` is where the camera's target was at the press. An orbit that began over something drawn
turns about it: `pivot` is that point (box space) and `pivot_screen` where it was on screen, which
the orbit keeps it at (`surface_pivot_target`). `nothing` turns about the target, as before.

`nothing` when no turn is in progress, which is also what a release restores.
"""
struct SurfaceDragAnchor
    cursor_x::Float32
    cursor_y::Float32
    azimuth::Float32
    elevation::Float32
    mode::Symbol
    target::NTuple{3,Float32}
    pivot::Union{Nothing,NTuple{3,Float32}}
    pivot_screen::NTuple{2,Float32}
end

SurfaceDragAnchor(cursor_x::Real, cursor_y::Real, azimuth::Real, elevation::Real,
    mode::Symbol=:orbit, target::NTuple{3,Float32}=(0.0f0, 0.0f0, 0.0f0)) =
    SurfaceDragAnchor(Float32(cursor_x), Float32(cursor_y), Float32(azimuth), Float32(elevation),
        mode, target, nothing, (0.0f0, 0.0f0))

# How far a zoom gesture may take the camera: 1 fits the box in the frame.
const SURFACE_MIN_ZOOM = 0.05f0
const SURFACE_MAX_ZOOM = 20.0f0

"""
    Plot3State(; azimuth, elevation, zoom, target, show_mesh, max_cells, axes, cache_id)

Where the viewer stands, how finely the data is drawn, and the plot's axes — everything a user of a
3D plot changes and an application stores.

The camera is an orthographic view from `azimuth` (radians, counter-clockwise about +z from +x) and
`elevation` (radians above the xy plane), `zoom` times the fitted size, looking at `target` (box
space; the origin is the fitted view's middle). `show_mesh` outlines facets; `max_cells` caps a
surface's facets per side.

`axes` decide what the box is and how it is ruled: `BoxAxes` (the default), `SphericalAxes` or
`CylindricalAxes`. They live here rather than in the style because their scale is something the
user zooms — see `axes_types.jl`.

Separate from `Plot3Style` for the reason every other plot here splits the two: this is what a user
changes and an application stores, the style is how the application looks.
"""
struct Plot3State
    azimuth::Float32        # Radians, counter-clockwise about +z from the +x axis
    elevation::Float32      # Radians above the xy plane; clamped short of straight down
    zoom::Float32           # 1 fits the box in the frame
    # The point, in box space, the camera looks at and turns about: drawn where the fitted box's
    # middle would be. Panning moves it (`surface_pan`); the origin is the fitted view.
    target::NTuple{3,Float32}
    show_mesh::Bool         # Facet outlines on the surface
    max_cells::Int          # Facets per side after decimation — see `surface_sample_indices`
    axes::AnyAxes3          # What the box is: `BoxAxes`, `SphericalAxes`, `CylindricalAxes`
    drag_anchor::Union{Nothing,SurfaceDragAnchor}   # Set while a turn is in progress
    cache_id::UInt64
end

"""
Straight down and straight up are excluded: at either the azimuth stops meaning anything and the
box degenerates to its own footprint, so a drag through the pole would spin the picture on the
spot. A degree short of the pole is invisible and keeps the frame well conditioned.
"""
const SURFACE_MAX_ELEVATION = Float32(π / 2) - 0.02f0

"""
How many facets a surface is drawn with, per side, before it is decimated.

The cost of a surface is its facet count: every one is four vertices and two triangles built on the
CPU, sorted by depth, and appended to one mesh. At the default the whole picture is a few thousand
triangles in one draw call, which is nothing; without a cap a 2048×2048 matrix would be four
million facets and the frame would simply stop.

Decimation is by stride (`surface_sample_indices`), which is the right reduction for a *shape*: it
keeps the extremes of the sampled rows rather than averaging a ridge away into its neighbourhood.
"""
const SURFACE_DEFAULT_MAX_CELLS = 48

function Plot3State(;
    azimuth::Real=-1.05f0,          # ~-60°, the classic three-quarter view
    elevation::Real=0.45f0,         # ~26° above the plane
    zoom::Real=1.0f0,
    target::NTuple{3,<:Real}=(0.0f0, 0.0f0, 0.0f0),
    show_mesh::Bool=true,
    max_cells::Integer=SURFACE_DEFAULT_MAX_CELLS,
    axes::AbstractAxes3=BoxAxes(),
    drag_anchor::Union{Nothing,SurfaceDragAnchor}=nothing,
    cache_id::UInt64=rand(UInt64)
)::Plot3State
    return Plot3State(Float32(azimuth),
        clamp(Float32(elevation), -SURFACE_MAX_ELEVATION, SURFACE_MAX_ELEVATION),
        max(Float32(zoom), SURFACE_MIN_ZOOM), Float32.(target), show_mesh, max(Int(max_cells), 2),
        axes, drag_anchor, cache_id)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function Plot3State(base::Plot3State;
    azimuth=base.azimuth,
    elevation=base.elevation,
    zoom=base.zoom,
    target=base.target,
    show_mesh=base.show_mesh,
    max_cells=base.max_cells,
    axes=base.axes,
    drag_anchor=base.drag_anchor,
    cache_id=base.cache_id
)::Plot3State
    return Plot3State(; azimuth, elevation, zoom, target, show_mesh, max_cells, axes, drag_anchor, cache_id)
end
