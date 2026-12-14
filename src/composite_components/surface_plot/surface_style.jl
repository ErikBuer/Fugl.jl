"""
Appearance of a surface plot: everything that is a colour, a width or a name, and nothing that is a
camera — where the viewer stands is `SurfaceState`, because it is the thing a user changes.

The defaults are the light plot palette the cartesian `PlotStyle` uses, so a surface dropped beside
a line plot does not read as a different application.
"""
struct SurfaceStyle
    background_color::Vec4{Float32}
    pane_color::Vec4{Float32}        # Fill of the three back walls of the box
    grid_color::Vec4{Float32}        # Tick grid drawn on those walls
    grid_width::Float32
    axis_color::Vec4{Float32}        # The box's own edges
    axis_width::Float32
    mesh_color::Vec4{Float32}        # Facet outlines on the surface itself
    mesh_width::Float32
    label_color::Vec4{Float32}
    label_size_points::Float32
    show_panes::Bool
    show_grid::Bool
    show_tick_labels::Bool
    show_box::Bool
    # How much of a facet's colour comes from its angle to the light rather than from its height.
    # 0 is a flat colormapped surface — every facet at one height the same colour, which reads as a
    # map rather than as a shape; 1 is fully shaded, where a fold catches light and the colormap is
    # hard to read a value off. The default keeps both legible.
    shading::Float32
    x_label::String
    y_label::String
    z_label::String
    tick_significant_digits::Int
    # Per-axis tick placement and naming — plain decimals by default, or fractions of a unit
    # (`PiTicks()`) where the axis is read in multiples of a constant. See `tick_format.jl`.
    x_tick_format::AbstractTickFormat
    y_tick_format::AbstractTickFormat
    z_tick_format::AbstractTickFormat
    anti_aliasing_width::Float32
end

function SurfaceStyle(;
    background_color=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    pane_color=Vec4{Float32}(0.95f0, 0.95f0, 0.96f0, 1.0f0),
    grid_color=Vec4{Float32}(0.78f0, 0.78f0, 0.80f0, 1.0f0),
    grid_width=1.0f0,
    axis_color=Vec4{Float32}(0.35f0, 0.35f0, 0.38f0, 1.0f0),
    axis_width=1.2f0,
    mesh_color=Vec4{Float32}(0.15f0, 0.15f0, 0.18f0, 0.55f0),
    mesh_width=0.8f0,
    label_color=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 1.0f0),
    label_size_points=11.0f0,
    show_panes=true,
    show_grid=true,
    show_tick_labels=true,
    show_box=true,
    shading=0.45f0,
    x_label="",
    y_label="",
    z_label="",
    tick_significant_digits=3,
    x_tick_format::AbstractTickFormat=NUMERIC_TICKS, # e.g. `PiTicks()` for an axis in radians
    y_tick_format::AbstractTickFormat=NUMERIC_TICKS,
    z_tick_format::AbstractTickFormat=NUMERIC_TICKS,
    anti_aliasing_width=1.5f0
)::SurfaceStyle
    return SurfaceStyle(
        Vec4{Float32}(background_color), Vec4{Float32}(pane_color),
        Vec4{Float32}(grid_color), Float32(grid_width),
        Vec4{Float32}(axis_color), Float32(axis_width),
        Vec4{Float32}(mesh_color), Float32(mesh_width),
        Vec4{Float32}(label_color), Float32(label_size_points),
        show_panes, show_grid, show_tick_labels, show_box,
        clamp(Float32(shading), 0.0f0, 1.0f0),
        x_label, y_label, z_label, Int(tick_significant_digits),
        x_tick_format, y_tick_format, z_tick_format, Float32(anti_aliasing_width))
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function SurfaceStyle(base::SurfaceStyle;
    background_color=base.background_color,
    pane_color=base.pane_color,
    grid_color=base.grid_color,
    grid_width=base.grid_width,
    axis_color=base.axis_color,
    axis_width=base.axis_width,
    mesh_color=base.mesh_color,
    mesh_width=base.mesh_width,
    label_color=base.label_color,
    label_size_points=base.label_size_points,
    show_panes=base.show_panes,
    show_grid=base.show_grid,
    show_tick_labels=base.show_tick_labels,
    show_box=base.show_box,
    shading=base.shading,
    x_label=base.x_label,
    y_label=base.y_label,
    z_label=base.z_label,
    tick_significant_digits=base.tick_significant_digits,
    x_tick_format=base.x_tick_format,
    y_tick_format=base.y_tick_format,
    z_tick_format=base.z_tick_format,
    anti_aliasing_width=base.anti_aliasing_width
)::SurfaceStyle
    return SurfaceStyle(; background_color, pane_color, grid_color, grid_width,
        axis_color, axis_width, mesh_color, mesh_width, label_color, label_size_points,
        show_panes, show_grid, show_tick_labels, show_box, shading,
        x_label, y_label, z_label, tick_significant_digits,
        x_tick_format, y_tick_format, z_tick_format, anti_aliasing_width)
end
