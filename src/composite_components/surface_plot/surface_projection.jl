"""
The unit box the data is drawn into: x and y each span 1, z spans `z_aspect`, centred on the origin.

Data is normalized onto this box before it is projected, so the picture does not change shape when
the numbers do — a surface in volts and a surface in gigahertz get the same cube, and the axes carry
the units.
"""
const SURFACE_BOX_SPAN = 1.0f0

"""
Where the camera is, what it considers up, and how the box lands on the screen.

`right`, `up` and `view` are an orthonormal frame in box coordinates: `view` points *from* the box
*toward* the camera, so a larger `dot(point, view)` means nearer the viewer — which is the whole of
the depth sort.
"""
struct SurfaceProjection
    center_x::Float32                    # Screen point the box centre lands on
    center_y::Float32
    scale::Float32                       # Screen points per unit of box space
    right::NTuple{3,Float32}
    up::NTuple{3,Float32}
    view::NTuple{3,Float32}
    x_range::Tuple{Float32,Float32}      # Data ranges the box's three axes span
    y_range::Tuple{Float32,Float32}
    z_range::Tuple{Float32,Float32}
    z_aspect::Float32                    # Box height, as a fraction of its footprint
    # The screen area the box was fitted to. What lies outside it is not seen; an element that loads
    # something for what is seen (a globe's tiles) asks it.
    area::Rectangle
end

"""
    surface_view_axes(azimuth, elevation) -> (right, up, view)

The camera frame for an azimuth (radians, measured counter-clockwise from +x about +z) and an
elevation (radians above the xy plane).

`right` stays horizontal in box space whatever the elevation, which is what keeps the vertical axis
of the box vertical on screen — a surface plot whose z axis leans is a surface plot nobody can read
a height off.
"""
function surface_view_axes(azimuth::Float32, elevation::Float32)
    sin_azimuth, cos_azimuth = sincos(azimuth)
    sin_elevation, cos_elevation = sincos(elevation)

    view = (cos_elevation * cos_azimuth, cos_elevation * sin_azimuth, sin_elevation)
    right = (-sin_azimuth, cos_azimuth, 0.0f0)
    up = (-sin_elevation * cos_azimuth, -sin_elevation * sin_azimuth, cos_elevation)
    return (Float32.(right), Float32.(up), Float32.(view))
end

"""
The span of a range, never zero — a constant surface, or a single column of samples, would
otherwise divide the whole picture by nothing.
"""
surface_span(range::Tuple{Float32,Float32})::Float32 =
    (span=range[2] - range[1]; isfinite(span) && abs(span) > 0.0f0 ? span : 1.0f0)

"""
    surface_cube_point(projection, x, y, z) -> (u, v, w)

A data point in box coordinates: each axis mapped onto its own extent of the unit box, so the three
are comparable however different their units are.
"""
function surface_cube_point(projection::SurfaceProjection, x::Real, y::Real, z::Real)
    x_mid = (projection.x_range[1] + projection.x_range[2]) / 2.0f0
    y_mid = (projection.y_range[1] + projection.y_range[2]) / 2.0f0
    z_mid = (projection.z_range[1] + projection.z_range[2]) / 2.0f0
    return (
        SURFACE_BOX_SPAN * (Float32(x) - x_mid) / surface_span(projection.x_range),
        SURFACE_BOX_SPAN * (Float32(y) - y_mid) / surface_span(projection.y_range),
        projection.z_aspect * (Float32(z) - z_mid) / surface_span(projection.z_range)
    )
end

"""
Screen position of a point already in box coordinates.
"""
function surface_project_cube(projection::SurfaceProjection, point::NTuple{3,Float32})::Point2f
    u = point[1] * projection.right[1] + point[2] * projection.right[2] + point[3] * projection.right[3]
    v = point[1] * projection.up[1] + point[2] * projection.up[2] + point[3] * projection.up[3]
    # Screen y grows downward, box y grows upward.
    return Point2f(projection.center_x + projection.scale * u, projection.center_y - projection.scale * v)
end

"""
Screen position of a data point.
"""
surface_project(projection::SurfaceProjection, x::Real, y::Real, z::Real)::Point2f =
    surface_project_cube(projection, surface_cube_point(projection, x, y, z))

"""
How near the viewer a point in box coordinates is. Larger is nearer; the unit is box space, and
only the ordering is ever used.
"""
surface_depth_cube(projection::SurfaceProjection, point::NTuple{3,Float32})::Float32 =
    point[1] * projection.view[1] + point[2] * projection.view[2] + point[3] * projection.view[3]

surface_depth(projection::SurfaceProjection, x::Real, y::Real, z::Real)::Float32 =
    surface_depth_cube(projection, surface_cube_point(projection, x, y, z))

"""
The eight corners of the box, in box coordinates.
"""
function surface_box_corners(z_aspect::Float32)::NTuple{8,NTuple{3,Float32}}
    half = SURFACE_BOX_SPAN / 2.0f0
    half_z = z_aspect / 2.0f0
    return (
        (-half, -half, -half_z), (half, -half, -half_z), (half, half, -half_z), (-half, half, -half_z),
        (-half, -half, half_z), (half, -half, half_z), (half, half, half_z), (-half, half, half_z)
    )
end

"""
    fit_surface_projection(area; azimuth, elevation, zoom, z_aspect, x_range, y_range, z_range)

A projection that places the whole box inside `area`, whatever angle it is seen from.

The fit is measured on the box's own eight corners rather than on the data: the box is what the
axes are drawn on, and a surface that bulges to the top of its z range must not push its own axis
frame out of the picture. `zoom` scales the result — above 1 the box is allowed to overflow, which
is what a user asking for a closer look means.
"""
function fit_surface_projection(area::Rectangle;
    azimuth::Float32, elevation::Float32, zoom::Float32=1.0f0, z_aspect::Float32=0.7f0,
    x_range::Tuple{Float32,Float32}, y_range::Tuple{Float32,Float32}, z_range::Tuple{Float32,Float32}
)::SurfaceProjection

    right, up, view = surface_view_axes(azimuth, elevation)

    minimum_u = Inf32
    maximum_u = -Inf32
    minimum_v = Inf32
    maximum_v = -Inf32
    for corner in surface_box_corners(z_aspect)
        u = corner[1] * right[1] + corner[2] * right[2] + corner[3] * right[3]
        v = corner[1] * up[1] + corner[2] * up[2] + corner[3] * up[3]
        minimum_u = min(minimum_u, u)
        maximum_u = max(maximum_u, u)
        minimum_v = min(minimum_v, v)
        maximum_v = max(maximum_v, v)
    end

    span_u = max(maximum_u - minimum_u, eps(Float32))
    span_v = max(maximum_v - minimum_v, eps(Float32))
    scale = zoom * min(area.width / span_u, area.height / span_v)

    # The box's projected extent is not centred on its centre at every angle, so the area is
    # centred on the *extent* — otherwise a rotated box drifts against its own frame.
    center_x = area.x + area.width / 2.0f0 - scale * (minimum_u + maximum_u) / 2.0f0
    center_y = area.y + area.height / 2.0f0 + scale * (minimum_v + maximum_v) / 2.0f0

    return SurfaceProjection(center_x, center_y, scale, right, up, view,
        x_range, y_range, z_range, z_aspect, area)
end
