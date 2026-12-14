"""
Where the viewer stands, what the shell spans, and which directions are shown.

All three are *view* settings — what the user changes and the application stores — and all three
change without the data changing. That is the same division `PolarState` makes, and the radial
limits are deliberately named the same: `r_min` is the origin, `r_max` is the shell, both in
whatever unit the data is in.

The camera is a whole `SurfaceState`, by composition rather than by copying its fields. That is
what lets `SurfacePlot`'s drag turn a pattern too: one anchored-drag implementation, one thing to
learn, and a camera that means the same in both plots. Its `z_aspect` is the one field with nothing
to say here — a pattern's box is a cube (see `fit_pattern_projection`) — and its `show_mesh`
defaults the other way: at the facet count a lobe needs, outlining every facet is a wash of grey
over the colour rather than a reading of the shape.

# The scale

While `auto_scale` is set, `r_min` and `r_max` follow the data's own extent and the stored values
are ignored; the first zoom clears it, exactly as `PolarState.auto_scale_r` works. Auto-scaling is
the right default for a quantity whose range is unknown and the *wrong* one for a dB scale, where
the interesting range is a fixed depth below the peak rather than all the way down to whatever the
deepest computed null happened to be — set the limits explicitly there, as the demo does.

# The directions

`theta_limits` and `phi_limits` clip what is drawn, in radians, and default to the whole sphere —
so by default an element is drawn over exactly its own range. They are for showing *less* than the
data covers: one hemisphere of a full-sphere pattern, or a single quadrant. A pattern that was only
ever computed over half a sphere needs nothing here; it says so in its own `theta_range`.
"""
struct PatternState
    camera::SurfaceState
    r_min::Float32
    r_max::Float32
    auto_scale::Bool
    theta_limits::Tuple{Float32,Float32}
    phi_limits::Tuple{Float32,Float32}
end

const PATTERN_FULL_THETA = (0.0f0, Float32(π))
const PATTERN_FULL_PHI = (0.0f0, 2.0f0 * Float32(π))

function PatternState(;
    camera::SurfaceState=SurfaceState(; max_cells=PATTERN_DEFAULT_MAX_CELLS, show_mesh=false),
    r_min::Real=0.0f0,
    r_max::Real=1.0f0,
    auto_scale::Bool=true,
    theta_limits::Tuple{Real,Real}=PATTERN_FULL_THETA,
    phi_limits::Tuple{Real,Real}=PATTERN_FULL_PHI,
    # The camera's own keywords, so a caller writing one state need not build two.
    azimuth::Union{Nothing,Real}=nothing,
    elevation::Union{Nothing,Real}=nothing,
    zoom::Union{Nothing,Real}=nothing,
    show_mesh::Union{Nothing,Bool}=nothing,
    max_cells::Union{Nothing,Integer}=nothing,
    cache_id::Union{Nothing,UInt64}=nothing
)::PatternState
    resolved_camera = SurfaceState(camera;
        azimuth=azimuth === nothing ? camera.azimuth : Float32(azimuth),
        elevation=elevation === nothing ? camera.elevation : Float32(elevation),
        zoom=zoom === nothing ? camera.zoom : Float32(zoom),
        show_mesh=show_mesh === nothing ? camera.show_mesh : show_mesh,
        max_cells=max_cells === nothing ? camera.max_cells : Int(max_cells),
        cache_id=cache_id === nothing ? camera.cache_id : cache_id)

    return PatternState(resolved_camera, Float32(r_min), Float32(r_max), auto_scale,
        (Float32(theta_limits[1]), Float32(theta_limits[2])),
        (Float32(phi_limits[1]), Float32(phi_limits[2])))
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function PatternState(base::PatternState;
    camera=base.camera,
    r_min=base.r_min,
    r_max=base.r_max,
    auto_scale=base.auto_scale,
    theta_limits=base.theta_limits,
    phi_limits=base.phi_limits
)::PatternState
    return PatternState(camera, Float32(r_min), Float32(r_max), auto_scale,
        (Float32(theta_limits[1]), Float32(theta_limits[2])),
        (Float32(phi_limits[1]), Float32(phi_limits[2])))
end

"""
The smallest span a zoom may close the scale down to, as a fraction of what it started at.

A `r_min` and an `r_max` that meet would put every facet at radius 0 or 1 with nothing in between —
a shell, or a dot, and no pattern either way. Relative rather than absolute because the unit is the
caller's: a hundredth is as meaningful in volts per metre as in decibels.
"""
const PATTERN_MIN_SCALE_FRACTION = 0.01f0

"""
    pattern_display_range(state, elements) -> (r_min, r_max)

What the shell spans: the state's own limits, or — while `auto_scale` is set — the extent of the
data.

A range that has collapsed to nothing is widened to something drawable, so a constant pattern (or
one sample) draws a shell rather than dividing every facet by zero.
"""
function pattern_display_range(state::PatternState,
    elements::Vector{<:AbstractPlotElement})::Tuple{Float32,Float32}

    r_min, r_max = state.r_min, state.r_max
    if state.auto_scale
        data = pattern_data_range(elements)
        data === nothing || ((r_min, r_max) = data)
    end

    r_max > r_min && return (r_min, r_max)
    return (r_min, r_min + 1.0f0)
end

"""
    pattern_display_angles(state, elements) -> (theta_range, phi_range)

The directions actually drawn: what the data covers, clipped to what the state asks for.

`nothing` for either range would mean the two do not meet — a view limit outside the data — which
is reported as an empty extent so the plot draws its graticule and no pattern, rather than drawing
the wrong thing.
"""
function pattern_display_angles(state::PatternState, elements::Vector{<:AbstractPlotElement})
    data_theta, data_phi = pattern_angular_extent(elements)
    theta = pattern_range_overlap(data_theta, state.theta_limits)
    phi = pattern_range_overlap(data_phi, state.phi_limits)
    return (theta === nothing ? (0.0f0, 0.0f0) : theta,
        phi === nothing ? (0.0f0, 0.0f0) : phi)
end

"""
    pattern_zoom(state, elements, step_fraction, adjust_max, adjust_min) -> PatternState

Where a zoom gesture leaves the radial scale: each limit asked for moves by `step_fraction` of the
current span (positive raises it) — about a tenth per wheel notch, as far as a trackpad swiped or a
pinch spread (`scroll_zoom_factor`, `pinch_zoom_factor`).

The two limits move like `PolarPlot`'s `r_max` and `r_min`, in proportion to the span, and for the
same reasons: a proportional step is the same gesture whatever the unit and
whatever the span, and moving a limit is what "zoom" means on a plot whose radius is a scale rather
than a distance.

Auto-scaling is dropped on the first notch. A user who has said what they want to see is not
overruled by the next frame of data — again `PolarState.auto_scale_r`'s rule.

The limits are resolved from `pattern_display_range` before being moved, so the first zoom of an
auto-scaled plot starts from what is on screen rather than from whatever the state was initialized
with.
"""
function pattern_zoom(state::PatternState, elements::Vector{<:AbstractPlotElement},
    step_fraction::Float32, adjust_max::Bool, adjust_min::Bool)::PatternState

    r_min, r_max = pattern_display_range(state, elements)
    span = r_max - r_min
    step = span * step_fraction
    minimum_span = span * PATTERN_MIN_SCALE_FRACTION

    new_max = adjust_max ? max(r_max + step, r_min + minimum_span) : r_max
    new_min = adjust_min ? min(r_min + step, new_max - minimum_span) : r_min

    return PatternState(state; r_min=new_min, r_max=new_max, auto_scale=false)
end
