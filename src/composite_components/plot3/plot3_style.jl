"""
    Plot3Style(; background_color, mesh_color, mesh_width, label_color, label_size_points, shading,
        tick_significant_digits, anti_aliasing_width, axes_style)

Appearance of a 3D plot: everything that is a colour, a width or a name, and nothing that is a
camera — where the viewer stands is `Plot3State`, because it is the thing a user changes.

What every kind of axes shares is here; what is particular to a kind — a box's panes and axis
names, a shell's rings and spokes — is its `axes_style` (`BoxAxesStyle`, `SphericalAxesStyle`,
`CylindricalAxesStyle`). A style whose `axes_style` is for another kind than the state's axes draws
those axes with their default look (`plot3_axes_style`).

The defaults are the light plot palette the cartesian `PlotStyle` uses, so a 3D plot dropped beside
a line plot does not read as a different application.
"""
struct Plot3Style
    background_color::Vec4{Float32}
    mesh_color::Vec4{Float32}        # Facet outlines on the data itself
    mesh_width::Float32
    label_color::Vec4{Float32}
    label_size_points::Float32
    # How much of a facet's colour comes from its angle to the light rather than from its value.
    # 0 is a flat colormapped surface — every facet at one height the same colour, which reads as a
    # map rather than as a shape; 1 is fully shaded, where a fold catches light and the colormap is
    # hard to read a value off. The default keeps both legible.
    shading::Float32
    tick_significant_digits::Int     # Digits in a tick's or a ring's number
    anti_aliasing_width::Float32
    axes_style::AbstractAxes3Style
end

function Plot3Style(;
    background_color=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    mesh_color=Vec4{Float32}(0.15f0, 0.15f0, 0.18f0, 0.55f0),
    mesh_width=0.8f0,
    label_color=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 1.0f0),
    label_size_points=11.0f0,
    shading=0.45f0,
    tick_significant_digits=3,
    anti_aliasing_width=1.5f0,
    axes_style::AbstractAxes3Style=BoxAxesStyle()
)::Plot3Style
    return Plot3Style(
        Vec4{Float32}(background_color),
        Vec4{Float32}(mesh_color), Float32(mesh_width),
        Vec4{Float32}(label_color), Float32(label_size_points),
        clamp(Float32(shading), 0.0f0, 1.0f0), Int(tick_significant_digits),
        Float32(anti_aliasing_width), axes_style)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function Plot3Style(base::Plot3Style;
    background_color=base.background_color,
    mesh_color=base.mesh_color,
    mesh_width=base.mesh_width,
    label_color=base.label_color,
    label_size_points=base.label_size_points,
    shading=base.shading,
    tick_significant_digits=base.tick_significant_digits,
    anti_aliasing_width=base.anti_aliasing_width,
    axes_style=base.axes_style
)::Plot3Style
    return Plot3Style(; background_color, mesh_color, mesh_width, label_color, label_size_points,
        shading, tick_significant_digits, anti_aliasing_width, axes_style)
end
