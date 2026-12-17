"""
    CornerRadii(; top_left=0, top_right=0, bottom_right=0, bottom_left=0)

A radius for each corner of a rectangle, as it is seen on screen.
"""
struct CornerRadii
    top_left::Float32
    top_right::Float32
    bottom_right::Float32
    bottom_left::Float32
end

CornerRadii(; top_left::Real=0.0f0, top_right::Real=0.0f0, bottom_right::Real=0.0f0, bottom_left::Real=0.0f0) =
    CornerRadii(Float32(top_left), Float32(top_right), Float32(bottom_right), Float32(bottom_left))

"""
The radii in the order the per-corner rectangle drawing takes them (`draw_configurable_rectangle`).
"""
corner_radii_vector(r::CornerRadii) = Vec4{Float32}(r.top_left, r.top_right, r.bottom_right, r.bottom_left)

struct ContainerStyle
    background_color::Vec4{<:Float32} #RGBA color
    border_color::Vec4{<:Float32} #RGBA color
    border_width::Float32
    padding::Float32
    corner_radius::Float32
    # On/off, not a width: any positive value anti-aliases the edge, `0` leaves it sharp. The band
    # itself is one global in device pixels (`ANTI_ALIASING_DEVICE_PIXELS`, `render_scale.jl`),
    # because how wide an edge must be smudged to hide the pixel grid is a property of the display,
    # not of the container. Kept as a `Float32` only so existing callers still construct; it wants
    # to be a `Bool`.
    anti_aliasing_width::Float32
    # Each corner's own radius, or `nothing` for `corner_radius` at all four.
    corner_radii::Union{Nothing,CornerRadii}
end

ContainerStyle(background_color, border_color, border_width, padding, corner_radius, anti_aliasing_width) =
    ContainerStyle(background_color, border_color, border_width, padding, corner_radius, anti_aliasing_width, nothing)

"""
The radii a container's corners are drawn with: its own `corner_radii`, or `corner_radius` at all four
when it has none.
"""
corner_radii_vector(style::ContainerStyle) = corner_radii_vector(style.corner_radii, style.corner_radius)
corner_radii_vector(radii::CornerRadii, ::Float32) = corner_radii_vector(radii)
corner_radii_vector(::Nothing, radius::Float32) = Vec4{Float32}(radius, radius, radius, radius)

function ContainerStyle(;
    background_color=Vec4{Float32}(0.88f0, 0.875f0, 0.88f0, 1.0f0),
    border_color=Vec4{Float32}(0.5f0, 0.5f0, 0.5f0, 1.0f0),
    border_width=1.0f0,
    padding::Float32=6f0,
    corner_radius::Float32=5.0f0,
    anti_aliasing_width::Float32=1.0f0,
    corner_radii::Union{Nothing,CornerRadii}=nothing
)
    return ContainerStyle(background_color, border_color, border_width, padding, corner_radius, anti_aliasing_width,
        corner_radii)
end