# ── The axes of a 3D plot ─────────────────────────────────────────────────────
#
# A `Plot3` is one machine — camera, navigation, one depth-sorted pass over every element — and its
# axes are what make it a box plot, a spherical plot or a cylindrical one. The axes decide:
#
# 1. how data is mapped into the box (per-axis ranges, or a radial scale and a fixed shell),
# 2. how much room their labels need around it,
# 3. how the box is fitted to the frame at a given angle,
# 4. what is drawn behind everything (a box's panes),
# 5. what decoration is depth-sorted with the data (a shell, rings, spokes),
# 6. what is written on top (ticks, ring and spoke labels),
# 7. which scroll gestures move their scale before the camera sees them.
#
# Each kind is two types: the axes themselves, which live in `Plot3State` because the user changes
# them (zooming a radial scale is moving `r_max`), and their look, which lives in `Plot3Style`. A
# style whose look is for another kind of axes is not an error: the axes draw with their default
# look (`plot3_axes_style`), so switching a plot's axes is only a state change.

"""Where a 3D plot's data is mapped and how it is ruled — see `axes_types.jl`."""
abstract type AbstractAxes3 end

"""How a 3D plot's axes look — the style half of `AbstractAxes3`."""
abstract type AbstractAxes3Style end

"""
Axes whose radius is a scale — a value drawn as a distance from a centre, read between `r_min` at
the centre and `r_max` at the rim. They share the radial-scale gestures (`radial_scale_gesture`)
and auto-scaling: while `auto_scale` is set the limits follow the data, and the first zoom clears it,
as `PolarState.auto_scale_r` does.
"""
abstract type AbstractRadialAxes3 <: AbstractAxes3 end

const PLOT3_FULL_THETA = (0.0f0, Float32(π))
const PLOT3_FULL_PHI = (0.0f0, 2.0f0 * Float32(π))

plot3_float_range(range)::Tuple{Float32,Float32} = (Float32(range[1]), Float32(range[2]))
plot3_float_range(::Nothing)::Nothing = nothing

# ── Box ───────────────────────────────────────────────────────────────────────

"""
    BoxAxes(; x_limits, y_limits, z_limits, z_aspect=0.7, equal_axes=false)

Three ticked axes around a box, each stretched onto its own data range — the axes of a height
field, a point cloud, a scene.

A limit left `nothing` follows the data. `z_aspect` is the box's height as a fraction of its
footprint. `equal_axes` grows every range to the longest span and draws a cube, so one unit is the
same length along all three axes: what a scene, or arrows in one physical space, need.
"""
struct BoxAxes <: AbstractAxes3
    x_limits::Union{Nothing,Tuple{Float32,Float32}}
    y_limits::Union{Nothing,Tuple{Float32,Float32}}
    z_limits::Union{Nothing,Tuple{Float32,Float32}}
    z_aspect::Float32
    equal_axes::Bool
end

function BoxAxes(;
    x_limits::Union{Nothing,Tuple{Real,Real}}=nothing,
    y_limits::Union{Nothing,Tuple{Real,Real}}=nothing,
    z_limits::Union{Nothing,Tuple{Real,Real}}=nothing,
    z_aspect::Real=0.7f0,
    equal_axes::Bool=false
)::BoxAxes
    return BoxAxes(plot3_float_range(x_limits), plot3_float_range(y_limits), plot3_float_range(z_limits),
        max(Float32(z_aspect), 0.0f0), equal_axes)
end

"""Copy-constructor: rebuild with selected fields replaced."""
BoxAxes(base::BoxAxes; x_limits=base.x_limits, y_limits=base.y_limits, z_limits=base.z_limits,
    z_aspect=base.z_aspect, equal_axes=base.equal_axes)::BoxAxes =
    BoxAxes(; x_limits, y_limits, z_limits, z_aspect, equal_axes)

"""
How a `BoxAxes` looks: the three back walls (`show_panes`), the tick grid on them, the box's
edges, and the tick labels and axis names outside it.
"""
struct BoxAxesStyle <: AbstractAxes3Style
    pane_color::Vec4{Float32}        # Fill of the three back walls of the box
    grid_color::Vec4{Float32}        # Tick grid drawn on those walls
    grid_width::Float32
    axis_color::Vec4{Float32}        # The box's own edges, and the tick marks
    axis_width::Float32
    show_panes::Bool
    show_grid::Bool
    show_tick_labels::Bool
    show_box::Bool
    x_label::String
    y_label::String
    z_label::String
    # Per-axis tick placement and naming — plain decimals by default, or fractions of a unit
    # (`PiTicks()`) where the axis is read in multiples of a constant. See `tick_format.jl`.
    x_tick_format::AnyTickFormat
    y_tick_format::AnyTickFormat
    z_tick_format::AnyTickFormat
end

function BoxAxesStyle(;
    pane_color=Vec4{Float32}(0.95f0, 0.95f0, 0.96f0, 1.0f0),
    grid_color=Vec4{Float32}(0.78f0, 0.78f0, 0.80f0, 1.0f0),
    grid_width=1.0f0,
    axis_color=Vec4{Float32}(0.35f0, 0.35f0, 0.38f0, 1.0f0),
    axis_width=1.2f0,
    show_panes=true,
    show_grid=true,
    show_tick_labels=true,
    show_box=true,
    x_label="",
    y_label="",
    z_label="",
    x_tick_format::AbstractTickFormat=NUMERIC_TICKS,
    y_tick_format::AbstractTickFormat=NUMERIC_TICKS,
    z_tick_format::AbstractTickFormat=NUMERIC_TICKS
)::BoxAxesStyle
    return BoxAxesStyle(Vec4{Float32}(pane_color), Vec4{Float32}(grid_color), Float32(grid_width),
        Vec4{Float32}(axis_color), Float32(axis_width),
        show_panes, show_grid, show_tick_labels, show_box,
        x_label, y_label, z_label, x_tick_format, y_tick_format, z_tick_format)
end

"""Copy-constructor: rebuild with selected fields replaced."""
BoxAxesStyle(base::BoxAxesStyle; pane_color=base.pane_color, grid_color=base.grid_color,
    grid_width=base.grid_width, axis_color=base.axis_color, axis_width=base.axis_width,
    show_panes=base.show_panes, show_grid=base.show_grid, show_tick_labels=base.show_tick_labels,
    show_box=base.show_box, x_label=base.x_label, y_label=base.y_label, z_label=base.z_label,
    x_tick_format=base.x_tick_format, y_tick_format=base.y_tick_format,
    z_tick_format=base.z_tick_format)::BoxAxesStyle =
    BoxAxesStyle(; pane_color, grid_color, grid_width, axis_color, axis_width, show_panes, show_grid,
        show_tick_labels, show_box, x_label, y_label, z_label, x_tick_format, y_tick_format, z_tick_format)

"""
A `BoxAxesStyle` with nothing drawn — no panes, grid, edges or labels, and so no margin: the axes of
a scene, where the model is the picture and a box around it is clutter.
"""
scene_axes_style()::BoxAxesStyle =
    BoxAxesStyle(; show_panes=false, show_grid=false, show_tick_labels=false, show_box=false)

# ── Spherical ─────────────────────────────────────────────────────────────────

"""
    SphericalAxes(; r_min=0, r_max=1, auto_scale=true, theta_limits=(0, π), phi_limits=(0, 2π))

A shell of meridians and parallels, rings of constant value and spokes through the centre: the
axes of a quantity drawn as a radius in every direction — a radiation pattern, `PolarPlot`'s third
dimension.

The radius is a scale, `(value − r_min)/(r_max − r_min)`, clipped: `r_min` is the origin, `r_max` the
shell, both in the data's unit — nothing here is decibels. A dB scale wants the limits set
explicitly with `r_min` a fixed depth below the peak; auto-scaling follows the data all the way down
to the deepest null.

`theta_limits` and `phi_limits` (radians, θ from +z, φ from +x) restrict the *view* — one hemisphere
of a full-sphere pattern, a quadrant. A pattern only ever computed over half a sphere says so in its
own `theta_range` and needs nothing here.

Data space is the unit shell: a Cartesian point at distance 1 from the origin is on the shell, and
an element in `coords=:spherical` has its radius put through the scale.
"""
struct SphericalAxes <: AbstractRadialAxes3
    r_min::Float32
    r_max::Float32
    auto_scale::Bool
    theta_limits::Tuple{Float32,Float32}
    phi_limits::Tuple{Float32,Float32}
end

function SphericalAxes(;
    r_min::Real=0.0f0,
    r_max::Real=1.0f0,
    auto_scale::Bool=true,
    theta_limits::Tuple{Real,Real}=PLOT3_FULL_THETA,
    phi_limits::Tuple{Real,Real}=PLOT3_FULL_PHI
)::SphericalAxes
    return SphericalAxes(Float32(r_min), Float32(r_max), auto_scale,
        plot3_float_range(theta_limits), plot3_float_range(phi_limits))
end

"""Copy-constructor: rebuild with selected fields replaced."""
SphericalAxes(base::SphericalAxes; r_min=base.r_min, r_max=base.r_max, auto_scale=base.auto_scale,
    theta_limits=base.theta_limits, phi_limits=base.phi_limits)::SphericalAxes =
    SphericalAxes(; r_min, r_max, auto_scale, theta_limits, phi_limits)

"""
How a `SphericalAxes` looks.

`label` is the unit the rings are written in and `ring_step` their spacing *in that unit* — neither
is decibels unless the caller says so.
"""
struct SphericalAxesStyle <: AbstractAxes3Style
    shell_color::Vec4{Float32}       # Meridians and parallels of the unit shell
    shell_width::Float32
    ring_color::Vec4{Float32}        # Constant-value rings in the equatorial plane
    ring_width::Float32
    spoke_color::Vec4{Float32}       # Radial lines through the centre, at `spoke_angles`
    spoke_width::Float32
    show_shell::Bool
    show_rings::Bool
    show_ring_labels::Bool
    show_spokes::Bool
    show_spoke_labels::Bool
    meridian_count::Int              # Meridians drawn around the shell
    parallel_count::Int              # Parallels between the poles
    ring_step::Float32               # Value between one ring and the next, in the data's unit
    spoke_angles::Vector{Float32}    # Azimuths the spokes and their labels sit at, in radians
    angle_label_format::Symbol       # :degrees or :radians, as `PolarState` spells it
    label::String                    # Unit the rings are labelled in, e.g. "dBi" or "V/m"
end

function SphericalAxesStyle(;
    shell_color=Vec4{Float32}(0.72f0, 0.72f0, 0.76f0, 1.0f0),
    shell_width=1.0f0,
    ring_color=Vec4{Float32}(0.55f0, 0.55f0, 0.60f0, 1.0f0),
    ring_width=1.0f0,
    spoke_color=Vec4{Float32}(0.45f0, 0.45f0, 0.50f0, 1.0f0),
    spoke_width=1.0f0,
    show_shell=true,
    show_rings=true,
    show_ring_labels=true,
    show_spokes=true,
    show_spoke_labels=true,
    meridian_count=8,
    parallel_count=5,
    ring_step=10.0f0,
    # The four cardinal azimuths: the principal planes a directional pattern is read in.
    spoke_angles=Float32[0.0, π/2, π, 3π/2],
    angle_label_format=:degrees,
    label=""
)::SphericalAxesStyle
    return SphericalAxesStyle(
        Vec4{Float32}(shell_color), Float32(shell_width),
        Vec4{Float32}(ring_color), Float32(ring_width),
        Vec4{Float32}(spoke_color), Float32(spoke_width),
        show_shell, show_rings, show_ring_labels, show_spokes, show_spoke_labels,
        max(Int(meridian_count), 0), max(Int(parallel_count), 0),
        max(Float32(ring_step), eps(Float32)),
        Float32[Float32(angle) for angle in spoke_angles], angle_label_format, label)
end

"""Copy-constructor: rebuild with selected fields replaced."""
SphericalAxesStyle(base::SphericalAxesStyle; shell_color=base.shell_color, shell_width=base.shell_width,
    ring_color=base.ring_color, ring_width=base.ring_width, spoke_color=base.spoke_color,
    spoke_width=base.spoke_width, show_shell=base.show_shell, show_rings=base.show_rings,
    show_ring_labels=base.show_ring_labels, show_spokes=base.show_spokes,
    show_spoke_labels=base.show_spoke_labels, meridian_count=base.meridian_count,
    parallel_count=base.parallel_count, ring_step=base.ring_step, spoke_angles=base.spoke_angles,
    angle_label_format=base.angle_label_format, label=base.label)::SphericalAxesStyle =
    SphericalAxesStyle(; shell_color, shell_width, ring_color, ring_width, spoke_color, spoke_width,
        show_shell, show_rings, show_ring_labels, show_spokes, show_spoke_labels, meridian_count,
        parallel_count, ring_step, spoke_angles, angle_label_format, label)

# ── Cylindrical ───────────────────────────────────────────────────────────────

"""
    CylindricalAxes(; r_min=0, r_max=1, auto_scale=true, phi_limits=(0, 2π), z_limits=nothing, z_aspect=1)

A polar plot extruded along z: the radius is a value against azimuth, read between `r_min` on the
z axis and `r_max` on the cylinder's wall, and z is an ordinary linear axis — polar cuts stacked over
frequency, time or elevation.

The radius is the same scale `SphericalAxes` uses and zooms with the same gestures. `z_limits`
`nothing` follows the data. `z_aspect` is the cylinder's height against its diameter.

Data space is the unit disc across and the data's own z up: a Cartesian point (1, 0, z) is on the
wall, and an element in `coords=:cylindrical` has its ρ put through the scale.
"""
struct CylindricalAxes <: AbstractRadialAxes3
    r_min::Float32
    r_max::Float32
    auto_scale::Bool
    phi_limits::Tuple{Float32,Float32}
    z_limits::Union{Nothing,Tuple{Float32,Float32}}
    z_aspect::Float32
end

function CylindricalAxes(;
    r_min::Real=0.0f0,
    r_max::Real=1.0f0,
    auto_scale::Bool=true,
    phi_limits::Tuple{Real,Real}=PLOT3_FULL_PHI,
    z_limits::Union{Nothing,Tuple{Real,Real}}=nothing,
    z_aspect::Real=1.0f0
)::CylindricalAxes
    return CylindricalAxes(Float32(r_min), Float32(r_max), auto_scale, plot3_float_range(phi_limits),
        plot3_float_range(z_limits), max(Float32(z_aspect), 0.0f0))
end

"""Copy-constructor: rebuild with selected fields replaced."""
CylindricalAxes(base::CylindricalAxes; r_min=base.r_min, r_max=base.r_max, auto_scale=base.auto_scale,
    phi_limits=base.phi_limits, z_limits=base.z_limits, z_aspect=base.z_aspect)::CylindricalAxes =
    CylindricalAxes(; r_min, r_max, auto_scale, phi_limits, z_limits, z_aspect)

"""
How a `CylindricalAxes` looks: the wall (its rim at the top and bottom and lines up it at the
spokes), rings of constant value and spokes on the floor, and a ticked z axis up the wall's
silhouette.
"""
struct CylindricalAxesStyle <: AbstractAxes3Style
    shell_color::Vec4{Float32}       # The wall: its two rims and the lines up it
    shell_width::Float32
    ring_color::Vec4{Float32}        # Constant-value rings on the floor
    ring_width::Float32
    spoke_color::Vec4{Float32}       # Radial lines on the floor, at `spoke_angles`
    spoke_width::Float32
    axis_color::Vec4{Float32}        # The z axis's tick marks
    axis_width::Float32
    show_shell::Bool
    show_rings::Bool
    show_ring_labels::Bool
    show_spokes::Bool
    show_spoke_labels::Bool
    show_tick_labels::Bool
    ring_step::Float32
    spoke_angles::Vector{Float32}
    angle_label_format::Symbol
    label::String                    # Unit the rings are labelled in
    z_label::String
    z_tick_format::AnyTickFormat
end

function CylindricalAxesStyle(;
    shell_color=Vec4{Float32}(0.72f0, 0.72f0, 0.76f0, 1.0f0),
    shell_width=1.0f0,
    ring_color=Vec4{Float32}(0.55f0, 0.55f0, 0.60f0, 1.0f0),
    ring_width=1.0f0,
    spoke_color=Vec4{Float32}(0.45f0, 0.45f0, 0.50f0, 1.0f0),
    spoke_width=1.0f0,
    axis_color=Vec4{Float32}(0.35f0, 0.35f0, 0.38f0, 1.0f0),
    axis_width=1.2f0,
    show_shell=true,
    show_rings=true,
    show_ring_labels=true,
    show_spokes=true,
    show_spoke_labels=true,
    show_tick_labels=true,
    ring_step=10.0f0,
    spoke_angles=Float32[0.0, π/2, π, 3π/2],
    angle_label_format=:degrees,
    label="",
    z_label="",
    z_tick_format::AbstractTickFormat=NUMERIC_TICKS
)::CylindricalAxesStyle
    return CylindricalAxesStyle(
        Vec4{Float32}(shell_color), Float32(shell_width),
        Vec4{Float32}(ring_color), Float32(ring_width),
        Vec4{Float32}(spoke_color), Float32(spoke_width),
        Vec4{Float32}(axis_color), Float32(axis_width),
        show_shell, show_rings, show_ring_labels, show_spokes, show_spoke_labels, show_tick_labels,
        max(Float32(ring_step), eps(Float32)),
        Float32[Float32(angle) for angle in spoke_angles], angle_label_format, label, z_label,
        z_tick_format)
end

"""Copy-constructor: rebuild with selected fields replaced."""
CylindricalAxesStyle(base::CylindricalAxesStyle; shell_color=base.shell_color,
    shell_width=base.shell_width, ring_color=base.ring_color, ring_width=base.ring_width,
    spoke_color=base.spoke_color, spoke_width=base.spoke_width, axis_color=base.axis_color,
    axis_width=base.axis_width, show_shell=base.show_shell, show_rings=base.show_rings,
    show_ring_labels=base.show_ring_labels, show_spokes=base.show_spokes,
    show_spoke_labels=base.show_spoke_labels, show_tick_labels=base.show_tick_labels,
    ring_step=base.ring_step, spoke_angles=base.spoke_angles,
    angle_label_format=base.angle_label_format, label=base.label, z_label=base.z_label,
    z_tick_format=base.z_tick_format)::CylindricalAxesStyle =
    CylindricalAxesStyle(; shell_color, shell_width, ring_color, ring_width, spoke_color, spoke_width,
        axis_color, axis_width, show_shell, show_rings, show_ring_labels, show_spokes, show_spoke_labels,
        show_tick_labels, ring_step, spoke_angles, angle_label_format, label, z_label, z_tick_format)

"""
    plot3_axes_style(style, axes) -> AbstractAxes3Style

The look `axes` draw with: the style's own when it is for this kind of axes, the kind's default
otherwise — so a plot whose axes are switched draws, rather than failing, until its style follows.
"""
plot3_axes_style(style::AbstractAxes3Style, ::BoxAxes)::BoxAxesStyle =
    style isa BoxAxesStyle ? style : BoxAxesStyle()
plot3_axes_style(style::AbstractAxes3Style, ::SphericalAxes)::SphericalAxesStyle =
    style isa SphericalAxesStyle ? style : SphericalAxesStyle()
plot3_axes_style(style::AbstractAxes3Style, ::CylindricalAxes)::CylindricalAxesStyle =
    style isa CylindricalAxesStyle ? style : CylindricalAxesStyle()

"""
The axes a `Plot3State` holds and the looks a `Plot3Style` holds: closed sets, so a call on either is
split into one static call per kind, which `juliac --trim` needs (an `AbstractAxes3` field would
make each a dispatch at run time). A new kind of axes joins both.
"""
const AnyAxes3 = Union{BoxAxes,SphericalAxes,CylindricalAxes}

"""The looks of `AnyAxes3`, one per kind."""
const AnyAxes3Style = Union{BoxAxesStyle,SphericalAxesStyle,CylindricalAxesStyle}
