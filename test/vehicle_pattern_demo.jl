using Fugl
using Fugl: Text, IntrinsicColumn, IntrinsicHeight, Plot3, Plot3Style, Plot3State, BoxAxes, BoxAxesStyle,
    AbstractPlotElement, Vec4, Mesh3Element, PatternElement, Vector3Element, Frame3, HorizontalSlider, SliderState
using GeometryBasics: Point3f

"""
A box from `low` to `high`, its faces wound outward.
"""
function box_mesh!(vertices, faces, low, high)
    base = length(vertices)
    for z in (low[3], high[3]), y in (low[2], high[2]), x in (low[1], high[1])
        push!(vertices, Point3f(x, y, z))
    end
    # Corners: 1 (x-,y-,z-) 2 (x+) 3 (y+) 4 (x+,y+), then the same at z+ as 5–8.
    quads = ((1, 3, 4, 2), (5, 6, 8, 7), (1, 2, 6, 5), (3, 7, 8, 4), (1, 5, 7, 3), (2, 4, 8, 6))
    for (a, b, c, d) in quads
        push!(faces, (base + a, base + b, base + c), (base + c, base + d, base + a))
    end
    return nothing
end

"""
A quad from four corners in order around it, as two triangles. Drawn two-sided, so the winding does
not matter.
"""
function quad_mesh!(vertices, faces, a, b, c, d)
    base = length(vertices)
    push!(vertices, Point3f(a...), Point3f(b...), Point3f(c...), Point3f(d...))
    push!(faces, (base + 1, base + 2, base + 3), (base + 3, base + 4, base + 1))
    return nothing
end

# The cabin: from the rear window to the windscreen along x, door to door along y, from the body's
# top to under the roof along z.
const CABIN_X = (-1.4, 0.8)
const CABIN_Y = (-0.8, 0.8)
const CABIN_Z = (1.1, 1.52)
const PILLAR = 0.08

"""
A vehicle 4.5 m long, its body frame at the middle of its floor, x forward: a body, and on it a roof
held up by four corner pillars. The sides between the pillars are left open for the windows
(`vehicle_windows`).
"""
function vehicle_mesh()
    vertices = Point3f[]
    faces = NTuple{3,Int}[]
    box_mesh!(vertices, faces, (-2.25, -0.9, 0.3), (2.25, 0.9, CABIN_Z[1]))
    box_mesh!(vertices, faces, (CABIN_X[1], CABIN_Y[1], CABIN_Z[2]), (CABIN_X[2], CABIN_Y[2], 1.6))
    for x in (CABIN_X[1], CABIN_X[2] - PILLAR), y in (CABIN_Y[1], CABIN_Y[2] - PILLAR)
        box_mesh!(vertices, faces, (x, y, CABIN_Z[1]), (x + PILLAR, y + PILLAR, CABIN_Z[2]))
    end
    return vertices, faces
end

"""
Two front seats and a rear bench, each a cushion and a backrest, on the floor inside the cabin.
"""
function vehicle_seats()
    vertices = Point3f[]
    faces = NTuple{3,Int}[]
    floor = CABIN_Z[1]
    function seat!(x_back, y_low, y_high)
        box_mesh!(vertices, faces, (x_back, y_low, floor), (x_back + 0.5, y_high, floor + 0.12))
        box_mesh!(vertices, faces, (x_back, y_low, floor + 0.12), (x_back + 0.1, y_high, floor + 0.38))
    end
    seat!(-0.4, -0.65, -0.1)
    seat!(-0.4, 0.1, 0.65)
    seat!(-1.3, -0.65, 0.65)
    return vertices, faces
end

"""
The glass between the pillars: windscreen, rear window and one pane down each side, two-sided.
"""
function vehicle_windows()
    vertices = Point3f[]
    faces = NTuple{3,Int}[]
    (x0, x1), (y0, y1), (z0, z1) = CABIN_X, CABIN_Y, CABIN_Z
    for x in (x0 + PILLAR / 2, x1 - PILLAR / 2)        # rear window and windscreen
        quad_mesh!(vertices, faces, (x, y0 + PILLAR, z0), (x, y1 - PILLAR, z0), (x, y1 - PILLAR, z1), (x, y0 + PILLAR, z1))
    end
    for y in (y0 + PILLAR / 2, y1 - PILLAR / 2)        # the sides
        quad_mesh!(vertices, faces, (x0 + PILLAR, y, z0), (x1 - PILLAR, y, z0), (x1 - PILLAR, y, z1), (x0 + PILLAR, y, z1))
    end
    return vertices, faces
end

const GLASS_COLOR = Vec4{Float32}(0.55f0, 0.75f0, 0.9f0, 0.3f0)
const SEAT_COLOR = Vec4{Float32}(0.25f0, 0.22f0, 0.2f0, 1.0f0)

"""
A patch-like pattern in dB over the upper hemisphere, tilted lobe along +x of its own frame.
"""
function patch_pattern(; n_theta=91, n_phi=181)
    thetas = range(0, π / 2, length=n_theta)
    phis = range(0, 2π, length=n_phi)
    return Float32[patch_gain_db(t, p) for t in thetas, p in phis]
end

patch_gain_db(theta, phi) = 10log10(max(cos(theta), 0)^2 * (1 + 0.6 * sin(theta) * cos(phi))^2 + 1e-4)

"""
The unit direction of a pattern's largest value, sampled over the upper hemisphere as `patch_pattern` is.
"""
function pattern_peak_direction(values)
    index = argmax(values)
    theta = range(0, π / 2, length=size(values, 1))[index[1]]
    phi = range(0, 2π, length=size(values, 2))[index[2]]
    return (sin(theta) * cos(phi), sin(theta) * sin(phi), cos(theta))
end

const VEHICLE_FRAME = Frame3(; position=(0, 0, 0), yaw=0.4)

function vehicle_pattern_elements(steer::Real, pattern_alpha::Real=1)
    vertices, faces = vehicle_mesh()
    seat_vertices, seat_faces = vehicle_seats()
    glass_vertices, glass_faces = vehicle_windows()
    pattern = patch_pattern()
    roof = VEHICLE_FRAME * Frame3(; position=(-0.3, 0, 1.6))
    turret = VEHICLE_FRAME * Frame3(; position=(1.6, 0, 1.1), yaw=steer, pitch=0.5)
    return AbstractPlotElement[
        Mesh3Element(vertices, faces; frame=VEHICLE_FRAME, cull_back_faces=true, label="Vehicle"),
        Mesh3Element(seat_vertices, seat_faces; frame=VEHICLE_FRAME, color=SEAT_COLOR, cull_back_faces=true,
            label="Seats"),
        # Translucent: drawn after everything opaque, so the seats show through it.
        Mesh3Element(glass_vertices, glass_faces; frame=VEHICLE_FRAME, color=GLASS_COLOR, label="Windows"),
        PatternElement(pattern; frame=roof, size=2.0, r_min=-25, r_max=6,
            theta_range=(0, π / 2), alpha=pattern_alpha, label="Roof antenna"),
        PatternElement(pattern; frame=turret, size=2.5, r_min=-25, r_max=6,
            theta_range=(0, π / 2), colormap=:plasma, alpha=pattern_alpha, label="Steered antenna"),
        # The steered beam's peak, given in the turret's own frame, so it turns with the slider.
        Vector3Element([Point3f(0, 0, 0)], [Point3f(3.6 .* pattern_peak_direction(pattern))]; frame=turret,
            width=2.5, head_size=14, color=Vec4{Float32}(0.85, 0.15, 0.15, 1), label="Beam peak"),
        # The vehicle's heading, in its body frame: forward is +x however the vehicle is placed.
        Vector3Element([Point3f(2.4, 0, 0.7)], [Point3f(1.5, 0, 0)]; frame=VEHICLE_FRAME, width=2.5,
            head_size=12, color=Vec4{Float32}(0.15, 0.2, 0.3, 1), label="Heading"),
    ]
end

vehicle_pattern_state() = Plot3State(; azimuth=-0.9f0, elevation=0.45f0, axes=BoxAxes(; equal_axes=true), show_mesh=false,
    cache_id=UInt64(0x7e41))

vehicle_pattern_plot(elements, state, on_state_change=(s) -> nothing) =
    Plot3(elements, Plot3Style(; axes_style=BoxAxesStyle(; x_label="x (m)", y_label="y (m)", z_label="z (m)")),
        state, on_state_change)

function vehicle_pattern_demo()
    state = Ref(vehicle_pattern_state())
    steer = Ref(SliderState(0.0, -Float64(π), Float64(π)))
    # See-through by default, so the vehicle and the seats behind its windows show under the patterns.
    opacity = Ref(SliderState(0.55, 0.0, 1.0))

    function ui()
        elements = vehicle_pattern_elements(steer[].value, opacity[].value)
        return IntrinsicColumn(AbstractView[
            IntrinsicHeight(Text("Antenna patterns on a vehicle — drag to turn, slider steers the front antenna")),
            IntrinsicHeight(HorizontalSlider(steer[]; on_state_change=(s) -> steer[] = s)),
            IntrinsicHeight(Text("Pattern opacity")),
            IntrinsicHeight(HorizontalSlider(opacity[]; on_state_change=(s) -> opacity[] = s)),
            vehicle_pattern_plot(elements, state[], (s) -> state[] = s),
        ])
    end

    Fugl.run(ui; title="Vehicle pattern demo", window_width_points=1000, window_height_points=760)
end


vehicle_pattern_demo()
