"""
    PlacedPatternElement(values; frame, size, r_min, r_max, theta_range, phi_range, ...)

A radiation pattern placed in a 3D scene: the shell a `PatternPlot` draws, in a `SurfacePlot`
beside the model of what carries it, turned and moved by `frame` and drawn `size` world units out
at its outer limit.

`values[θ, φ]` and the angles are a `PatternElement`'s (θ from the frame's own +z, φ from its +x;
ends inclusive). So a pattern computed boresight-up in the antenna's coordinates is drawn as it
is, with the frame saying where the antenna is and which way it looks: `vehicle * mount` for an
antenna on something that moves (see `Frame3`).

# Scale

The radius is `size · (value − r_min)/(r_max − r_min)`, clipped — `PatternPlot`'s mapping, with
the shell measured in the scene's units. The unit of `values` is yours, as everywhere in the
pattern code. Without limits a pattern spans its own data; give two patterns the same
`r_min`, `r_max` and `size` to compare them. (A dB floor well below the peak is what makes
sidelobes visible; nothing here picks one.)

Draw it with `SurfaceState(; equal_axes=true)`: a pattern stretched axis by axis is no longer the
pattern. `alpha` below 1 draws it see-through, so the model carrying it shows inside.
"""
struct PlacedPatternElement <: AbstractPlot3Element
    values::Matrix{Float32}
    theta_range::Tuple{Float32,Float32}
    phi_range::Tuple{Float32,Float32}
    frame::Frame3
    size::Float32
    r_min::Float32
    r_max::Float32
    colormap::Symbol
    alpha::Float32
    max_cells::Int
    show_cut_faces::Bool
    label::String
    muted::Bool
    hovered::Bool
end

function PlacedPatternElement(values::AbstractMatrix{<:Real};
    frame::Frame3=IDENTITY_FRAME,
    size::Real=1,
    r_min::Union{Nothing,Real}=nothing,
    r_max::Union{Nothing,Real}=nothing,
    theta_range::Tuple{Real,Real}=(0, π),
    phi_range::Tuple{Real,Real}=(0, 2π),
    colormap::Symbol=:viridis,
    alpha::Real=1,
    max_cells::Integer=PATTERN_DEFAULT_MAX_CELLS,
    show_cut_faces::Bool=true,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::PlacedPatternElement
    data = Matrix{Float32}(values)
    extent = something(plot3_finite_range(data), (0.0f0, 1.0f0))
    return PlacedPatternElement(data,
        (Float32(theta_range[1]), Float32(theta_range[2])),
        (Float32(phi_range[1]), Float32(phi_range[2])),
        frame, Float32(size),
        Float32(something(r_min, extent[1])), Float32(something(r_max, extent[2])),
        colormap, clamp(Float32(alpha), 0.0f0, 1.0f0), Int(max_cells), show_cut_faces, label, muted, hovered)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function PlacedPatternElement(elem::PlacedPatternElement;
    values=elem.values, theta_range=elem.theta_range, phi_range=elem.phi_range,
    frame=elem.frame, size=elem.size, r_min=elem.r_min, r_max=elem.r_max,
    colormap=elem.colormap, alpha=elem.alpha, max_cells=elem.max_cells, show_cut_faces=elem.show_cut_faces,
    label=elem.label, muted=elem.muted, hovered=elem.hovered
)::PlacedPatternElement
    return PlacedPatternElement(values, theta_range, phi_range, frame, Float32(size),
        Float32(r_min), Float32(r_max), colormap, clamp(Float32(alpha), 0.0f0, 1.0f0), Int(max_cells), show_cut_faces, label, muted, hovered)
end

toggle_mute(elem::PlacedPatternElement) = PlacedPatternElement(elem; muted=(!elem.muted))
toggle_hover(elem::PlacedPatternElement) = PlacedPatternElement(elem; hovered=(!elem.hovered))

"""
The samples drawn — decimated to `max_cells` per axis — as their indices and angles along θ and φ.
"""
placed_pattern_samples(element::PlacedPatternElement) = (
    pattern_sample_angles(element.theta_range, size(element.values, 1), element.max_cells),
    pattern_sample_angles(element.phi_range, size(element.values, 2), element.max_cells))

"""Where a value at (θ, φ) is drawn, in the scene."""
placed_pattern_point(element::PlacedPatternElement, value::Real, theta::Float32, phi::Float32)::Point3f =
    frame_point(element.frame,
        (element.size * pattern_radius(value, element.r_min, element.r_max)) .* pattern_direction(theta, phi))

"""Every drawn sample's point, origin included (a pattern's cut faces and nulls reach it)."""
function placed_pattern_points(element::PlacedPatternElement)
    (theta_indices, theta_angles), (phi_indices, phi_angles) = placed_pattern_samples(element)
    points = Point3f[element.frame.origin]
    for (theta_slot, theta_index) in enumerate(theta_indices), (phi_slot, phi_index) in enumerate(phi_indices)
        push!(points, placed_pattern_point(element, element.values[theta_index, phi_index],
            theta_angles[theta_slot], phi_angles[phi_slot]))
    end
    return points
end

function get_element_bounds(element::PlacedPatternElement)::Tuple{Float32,Float32,Float32,Float32}
    extent = plot3_point_extent(placed_pattern_points(element))
    extent === nothing && return (0.0f0, 1.0f0, 0.0f0, 1.0f0)
    return (extent[1][1], extent[2][1], extent[1][2], extent[2][2])
end

function plot3_value_range(element::PlacedPatternElement)::Union{Nothing,Tuple{Float32,Float32}}
    extent = plot3_point_extent(placed_pattern_points(element))
    extent === nothing && return nothing
    return (extent[1][3], extent[2][3])
end

has_plot3_geometry(::PlacedPatternElement)::Bool = true

plot3_content_hash(element::PlacedPatternElement)::UInt =
    hash((plot3_bits_hash(element.values), element.theta_range, element.phi_range, element.frame,
        element.size, element.r_min, element.r_max, element.colormap, element.alpha, element.max_cells,
        element.show_cut_faces))

"""
The shell, through the builder `PatternPlot` uses too (`push_pattern_shell!`): culled triangles by
their winding, coloured from the corners that have a value, closed by cut faces where the angular
range stops — each placed by the element's frame and size.
"""
function plot3_geometry(element::PlacedPatternElement, state::SurfaceState, style::SurfaceStyle)::Plot3Geometry
    geometry = Plot3Geometry()
    theta_count, phi_count = size(element.values)
    (theta_count >= 2 && phi_count >= 2) || return geometry
    theta, phi = placed_pattern_samples(element)
    return push_pattern_shell!(geometry, element.values, theta, phi,
        (value, theta, phi) -> placed_pattern_point(element, value, theta, phi),
        element.frame.origin,
        direction -> frame_direction(element.frame, direction),
        values -> pattern_value_color(element.colormap, values, element.r_min, element.r_max; alpha=element.alpha);
        mesh_color=state.show_mesh ? style.mesh_color : nothing, mesh_width=style.mesh_width,
        cut_faces=element.show_cut_faces)
end
