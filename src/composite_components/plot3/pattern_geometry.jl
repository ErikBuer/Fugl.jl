"""
A pattern's shell as `Plot3Geometry`: the one builder behind `PatternElement`, wherever it is drawn.
Where a sample lands is `place` — a unit shell in a `SphericalPlot`'s box, or `size` world units out
in a frame in a scene — so the rules below live in one place.

# Culling, by winding

A closed shell has no exact back-to-front order, so its back faces are dropped (`cull` on every
triangle) and what is left is depth-sorted or depth-buffered. The outward side comes from each
triangle's **winding**, in the corner order the (θ, φ) loop builds — which is the parametrisation's
orientation, so the sign is the same over the whole shell: `r(θ, φ)` is a radial graph.

It is asked of a **triangle**, split along the 1–3 diagonal the mesh draws, never of the cell. A cell
pinching into a null is far from planar, and its halves can face opposite ways; culling it whole
dropped the visible half, which showed the background through the side of a lobe.

Deriving "outward" from the facet's centre instead (a star-shaped surface points away from the
origin) is true and useless exactly where it matters: in a deep null the surface *is* at the origin,
its centre is rounding noise, and about half the facets between the lobes were culled.

# Colour

By value, not radius, through the colormap, averaged over the corners that **have** a value
(`pattern_value_color`). A true null is `-Inf` — a dipole's axis, the space behind a half-space
element — and counting it as the floor drags the whole facet to the darkest colour the map has, so
the ring of facets around a null reads as a dark blade. The geometry still pinches to the origin at
that corner, which is what a null is; only the colour must not be invented.

# Cut faces

Where an angular range stops with the value still above the floor — a measured hemisphere, a
truncated scan — the shell is open, and with its inside culled the eye goes straight through it.
Each open rim is closed with the face the cut makes: a fan from the origin out to the rim, in the
plane of the boundary, so the pattern reads as the solid body it describes (everything from the
origin out to `r(θ, φ)`) cut by that plane. The poles are not rims, and nor are the ends of a full
turn in φ. Nothing is drawn where the rim has collapsed to the origin — the usual case for an
antenna whose element pattern nulls at the horizon — since a fan of zero area covers nothing.
"""

"""
    pattern_value_color(colormap, values, r_min, r_max; alpha=1) -> Vec4{Float32}

The colour of a facet from the values at its corners that are finite (see the notes above); all of
them non-finite is the floor.
"""
function pattern_value_color(colormap::Symbol, values, r_min::Float32, r_max::Float32;
    alpha::Float32=1.0f0)::Vec4{Float32}
    finite_count = count(isfinite, values)
    mean_value = finite_count == 0 ? r_min :
                 sum(value -> isfinite(value) ? Float32(value) : 0.0f0, values) / finite_count
    span = r_max - r_min
    span > 0.0f0 || (span = 1.0f0)
    red, green, blue = colormap_color(colormap, clamp((mean_value - r_min) / span, 0.0f0, 1.0f0))
    return Vec4{Float32}(red, green, blue, alpha)
end

"""
    push_pattern_shell!(geometry, values, (theta_indices, theta_angles), (phi_indices, phi_angles),
        place, origin, turn, color; mesh_color, mesh_width, cut_faces) -> geometry

The shell over the samples given — `values[theta_indices[i], phi_indices[j]]` drawn at
`(theta_angles[i], phi_angles[j])` — as culled triangles, each cell's outline after it when
`mesh_color` is given, and the cut faces closing its open rims when `cut_faces` is set.

`place(value, θ, φ)` answers where a sample lands; `origin` is where a null lands (the fans' apex),
`turn(direction)` carries a direction in the pattern's own coordinates to the geometry's (for the
cut faces' outward side), and `color(values)` colours a facet from its corners' values.
"""
function push_pattern_shell!(geometry::Plot3Geometry, values::AbstractMatrix{Float32},
    theta::Tuple{Vector{Int},Vector{Float32}}, phi::Tuple{Vector{Int},Vector{Float32}},
    place::Function, origin::Point3f, turn::Function, color::Function;
    mesh_color::Union{Nothing,Vec4{Float32}}=nothing, mesh_width::Float32=1.0f0,
    cut_faces::Bool=true)

    theta_indices, theta_angles = theta
    phi_indices, phi_angles = phi
    (length(theta_indices) >= 2 && length(phi_indices) >= 2) || return geometry

    for theta_slot in 1:(length(theta_indices)-1), phi_slot in 1:(length(phi_indices)-1)
        theta_low, theta_high = theta_angles[theta_slot], theta_angles[theta_slot+1]
        phi_low, phi_high = phi_angles[phi_slot], phi_angles[phi_slot+1]
        corner_values = (values[theta_indices[theta_slot], phi_indices[phi_slot]],
            values[theta_indices[theta_slot+1], phi_indices[phi_slot]],
            values[theta_indices[theta_slot+1], phi_indices[phi_slot+1]],
            values[theta_indices[theta_slot], phi_indices[phi_slot+1]])
        corners = (place(corner_values[1], theta_low, phi_low),
            place(corner_values[2], theta_high, phi_low),
            place(corner_values[3], theta_high, phi_high),
            place(corner_values[4], theta_low, phi_high))
        facet_color = color(corner_values)

        push_plot3_triangle!(geometry, corners[1], corners[2], corners[3], facet_color, true)
        push_plot3_triangle!(geometry, corners[3], corners[4], corners[1], facet_color, true)
        if mesh_color !== nothing
            for index in 1:4
                push_plot3_edge!(geometry, corners[index], corners[mod1(index + 1, 4)],
                    mesh_color, mesh_width)
            end
        end
    end

    cut_faces && push_pattern_cut_faces!(geometry, values, theta, phi, place, origin, turn, color)
    return geometry
end

"""
Close the shell where its ranges stop, with a fan from `origin` to each open rim, each triangle wound
so its front is the cut's outward side — the direction θ increases in at a θ rim (its negation at
the low one), across the meridional half-plane at a φ rim. *Not* the radial direction the shell's own
culling uses, which lies inside the face rather than across it.
"""
function push_pattern_cut_faces!(geometry::Plot3Geometry, values::AbstractMatrix{Float32},
    theta_samples::Tuple{Vector{Int},Vector{Float32}}, phi_samples::Tuple{Vector{Int},Vector{Float32}},
    place::P, origin::Point3f, turn::T, color::C) where {P<:Function,T<:Function,C<:Function}

    theta_indices, theta_angles = theta_samples
    phi_indices, phi_angles = phi_samples
    phi_low, phi_high = first(phi_angles), last(phi_angles)
    full_turn = abs((phi_high - phi_low) - 2.0f0 * Float32(π)) < 1.0f-3

    function fan(outward_local, rim_values, rim_angles)
        outward = Vec3f(turn(outward_local)...)
        rim = Point3f[place(value, theta, phi) for (value, (theta, phi)) in zip(rim_values, rim_angles)]
        for index in 1:(length(rim)-1)
            near, far = rim[index], rim[index+1]
            normal = LinearAlgebra.cross(Vec3f(near - origin), Vec3f(far - origin))
            LinearAlgebra.dot(normal, outward) < 0.0f0 && ((near, far) = (far, near))
            push_plot3_triangle!(geometry, origin, near, far,
                color((rim_values[index], rim_values[index+1])), true)
        end
    end

    function theta_rim(slot::Int, outward_sign::Float32)
        rim_theta = theta_angles[slot]
        sin_theta, cos_theta = sincos(rim_theta)
        phi_mid = (phi_low + phi_high) / 2.0f0
        fan(outward_sign .* (cos_theta * cos(phi_mid), cos_theta * sin(phi_mid), -sin_theta),
            Float32[values[theta_indices[slot], index] for index in phi_indices],
            Tuple{Float32,Float32}[(rim_theta, phi) for phi in phi_angles])
    end

    function phi_rim(slot::Int, outward_sign::Float32)
        rim_phi = phi_angles[slot]
        sin_phi, cos_phi = sincos(rim_phi)
        fan(outward_sign .* (-sin_phi, cos_phi, 0.0f0),
            Float32[values[index, phi_indices[slot]] for index in theta_indices],
            Tuple{Float32,Float32}[(theta, rim_phi) for theta in theta_angles])
    end

    # The poles are not rims: the surface closes on itself there.
    first(theta_angles) > 1.0f-3 && theta_rim(1, -1.0f0)
    last(theta_angles) < Float32(π) - 1.0f-3 && theta_rim(length(theta_angles), 1.0f0)
    if !full_turn
        phi_rim(1, -1.0f0)
        phi_rim(length(phi_angles), 1.0f0)
    end
    return geometry
end
