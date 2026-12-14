"""
    SmithState(; z0, normalized, zoom, center_re, center_im, cache_id)

What a Smith chart shows besides its traces: the reference impedance, and the view — how far it is
zoomed in (`zoom`, 1 = the whole unit disc fits) and which Γ sits at its centre. Ctrl/Cmd + scroll
zooms about the cursor, a middle-button drag pans, a double-click gives the whole chart back.

- `drag_anchor`: the Γ under the pointer when a pan began, which the pan keeps under it. Not user
  managed.
"""
struct SmithState
    z0::Float32
    normalized::Bool
    zoom::Float32
    center_re::Float32
    center_im::Float32
    drag_anchor::Union{Nothing,Tuple{Float32,Float32}}
    cache_id::UInt64
end

function SmithState(; z0::Float32=50.0f0, normalized::Bool=true, zoom::Float32=1.0f0,
    center_re::Float32=0.0f0, center_im::Float32=0.0f0, cache_id::UInt64=rand(UInt64))::SmithState
    return SmithState(z0, normalized, zoom, center_re, center_im, nothing, cache_id)
end

function SmithState(base::SmithState; z0=base.z0, normalized=base.normalized, zoom=base.zoom,
    center_re=base.center_re, center_im=base.center_im, drag_anchor=base.drag_anchor,
    cache_id=base.cache_id)::SmithState
    return SmithState(z0, normalized, zoom, center_re, center_im, drag_anchor, cache_id)
end

"""Whether the chart is showing anything other than the whole unit disc."""
smith_view_is_zoomed(state::SmithState)::Bool =
    state.zoom != 1.0f0 || state.center_re != 0.0f0 || state.center_im != 0.0f0

"""`state` showing the whole chart again, with any pan in progress forgotten."""
reset_smith_view(state::SmithState)::SmithState =
    SmithState(state; zoom=1.0f0, center_re=0.0f0, center_im=0.0f0, drag_anchor=nothing)

"""How far a Smith chart may be zoomed in or out, as a multiple of the whole-disc view."""
const SMITH_MIN_ZOOM = 0.5f0
const SMITH_MAX_ZOOM = 200.0f0
