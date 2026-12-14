"""
Appearance of a pattern plot: everything that is a colour, a width or a name, and nothing that is a
camera — where the viewer stands is `SurfaceState`, shared with the surface plot so one drag
implementation turns both.

The graticule is polar rather than Cartesian, which is the whole difference from `SurfaceStyle`: a
pattern is read as "how far out, in which direction", so what is drawn around it is a shell of
meridians and parallels, rings of constant value, and spokes through the centre at the azimuths
worth naming — not a box with three ticked axes.

`label` is the unit the rings are written in and `ring_step` is their spacing *in that unit*.
Neither is decibels unless the caller says so: see [`PatternElement`](@ref).
"""
struct PatternStyle
    background_color::Vec4{Float32}
    shell_color::Vec4{Float32}       # Meridians and parallels of the unit shell
    shell_width::Float32
    ring_color::Vec4{Float32}        # Constant-value rings in the equatorial plane
    ring_width::Float32
    spoke_color::Vec4{Float32}       # Radial lines through the centre, at `spoke_angles`
    spoke_width::Float32
    mesh_color::Vec4{Float32}        # Facet outlines on the pattern itself
    mesh_width::Float32
    label_color::Vec4{Float32}
    label_size_points::Float32
    show_shell::Bool
    show_rings::Bool
    show_ring_labels::Bool
    show_spokes::Bool
    show_spoke_labels::Bool
    show_cut_faces::Bool             # Close the pattern where its angular range ends
    meridian_count::Int              # Meridians drawn around the shell
    parallel_count::Int              # Parallels between the poles
    ring_step::Float32               # Value between one ring and the next, in the data's unit
    spoke_angles::Vector{Float32}    # Azimuths the spokes and their labels sit at, in radians
    angle_label_format::Symbol       # :degrees or :radians, as `PolarState` spells it
    # How much of a facet's colour comes from its angle to the light rather than from its gain.
    # Same trade as `SurfaceStyle.shading`: 0 reads as a map, 1 as a shape with the colours hard to
    # value.
    shading::Float32
    label::String                    # Unit the rings are labelled in, e.g. "dBi" or "V/m"
    tick_significant_digits::Int     # Digits in a ring's own number
    anti_aliasing_width::Float32
end

function PatternStyle(;
    background_color=Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0),
    shell_color=Vec4{Float32}(0.72f0, 0.72f0, 0.76f0, 1.0f0),
    shell_width=1.0f0,
    ring_color=Vec4{Float32}(0.55f0, 0.55f0, 0.60f0, 1.0f0),
    ring_width=1.0f0,
    spoke_color=Vec4{Float32}(0.45f0, 0.45f0, 0.50f0, 1.0f0),
    spoke_width=1.0f0,
    mesh_color=Vec4{Float32}(0.15f0, 0.15f0, 0.18f0, 0.35f0),
    mesh_width=0.8f0,
    label_color=Vec4{Float32}(0.0f0, 0.0f0, 0.0f0, 1.0f0),
    label_size_points=11.0f0,
    show_shell=true,
    show_rings=true,
    show_ring_labels=true,
    show_spokes=true,
    show_spoke_labels=true,
    show_cut_faces=true,
    meridian_count=8,
    parallel_count=5,
    ring_step=10.0f0,
    # The four cardinal azimuths: the principal planes a directional pattern is read in.
    spoke_angles=Float32[0.0, π/2, π, 3π/2],
    angle_label_format=:degrees,
    shading=0.45f0,
    label="",
    tick_significant_digits=3,
    anti_aliasing_width=1.5f0
)::PatternStyle
    return PatternStyle(
        Vec4{Float32}(background_color),
        Vec4{Float32}(shell_color), Float32(shell_width),
        Vec4{Float32}(ring_color), Float32(ring_width),
        Vec4{Float32}(spoke_color), Float32(spoke_width),
        Vec4{Float32}(mesh_color), Float32(mesh_width),
        Vec4{Float32}(label_color), Float32(label_size_points),
        show_shell, show_rings, show_ring_labels, show_spokes, show_spoke_labels, show_cut_faces,
        max(Int(meridian_count), 0), max(Int(parallel_count), 0),
        max(Float32(ring_step), eps(Float32)),
        Float32[Float32(angle) for angle in spoke_angles], angle_label_format,
        clamp(Float32(shading), 0.0f0, 1.0f0),
        label, Int(tick_significant_digits), Float32(anti_aliasing_width))
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function PatternStyle(base::PatternStyle;
    background_color=base.background_color,
    shell_color=base.shell_color,
    shell_width=base.shell_width,
    ring_color=base.ring_color,
    ring_width=base.ring_width,
    spoke_color=base.spoke_color,
    spoke_width=base.spoke_width,
    mesh_color=base.mesh_color,
    mesh_width=base.mesh_width,
    label_color=base.label_color,
    label_size_points=base.label_size_points,
    show_shell=base.show_shell,
    show_rings=base.show_rings,
    show_ring_labels=base.show_ring_labels,
    show_spokes=base.show_spokes,
    show_spoke_labels=base.show_spoke_labels,
    show_cut_faces=base.show_cut_faces,
    meridian_count=base.meridian_count,
    parallel_count=base.parallel_count,
    ring_step=base.ring_step,
    spoke_angles=base.spoke_angles,
    angle_label_format=base.angle_label_format,
    shading=base.shading,
    label=base.label,
    tick_significant_digits=base.tick_significant_digits,
    anti_aliasing_width=base.anti_aliasing_width
)::PatternStyle
    return PatternStyle(; background_color, shell_color, shell_width, ring_color, ring_width,
        spoke_color, spoke_width, mesh_color, mesh_width, label_color, label_size_points,
        show_shell, show_rings, show_ring_labels, show_spokes, show_spoke_labels, show_cut_faces,
        meridian_count, parallel_count, ring_step, spoke_angles, angle_label_format,
        shading, label, tick_significant_digits, anti_aliasing_width)
end
