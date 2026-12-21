"""
Partial bounds specification for initial view
"""
struct PartialBounds
    x_min::Union{Float32,Nothing}
    x_max::Union{Float32,Nothing}
    y_min::Union{Float32,Nothing}
    y_max::Union{Float32,Nothing}
end

"""
    PlotState(initial_bounds, current_bounds, auto_scale, cache_id)

Represents the state of a plot, including axis bounds, scaling, and cache information.

Fields:
- `initial_bounds`: User-defined initial view bounds (preserved during drag operations). Can be Rectangle, PartialBounds, or Nothing.
- `current_bounds`: Current view bounds (after zoom/pan). If nothing, falls back to initial_bounds or auto-scale.
- `auto_scale`: Bool, whether to automatically scale axes to fit data when no bounds are specified.
- `cache_id`: Identifier for this plot's render cache. Defaults to a fresh id, which is only
  correct for a `PlotState` that is itself stored across frames. A `PlotState` *constructed
  every frame* for what is logically the same on-screen plot must be given a stable id
  (derive it from that element's own persistent id), or every frame looks up an unknown
  cache entry, allocates a new framebuffer + texture for it, re-renders the whole plot into
  it, and leaves the previous one in `_render_caches` — the content-hash cache can never
  hit, and GPU memory grows for as long as the plot is on screen. See `Rotate`'s `cache_id`
  for the same hazard.
- `drag_cursor_position`: Plot coordinate where drag started. Not user managed.
- `is_dragging`: Whether plot is being dragged. Not user managed.
"""
struct PlotState
    # User-defined initial view bounds (preserved during drag operations)
    initial_bounds::Union{Rectangle,PartialBounds,Nothing}
    # Current zoom/view bounds (for user-controlled zooming)
    current_bounds::Union{Rectangle,Nothing}
    auto_scale::Bool
    # Cache ID for render caching
    cache_id::UInt64
    # Drag state tracking
    drag_cursor_position::Union{Nothing,Tuple{Float32,Float32}}
    is_dragging::Bool
end

"""
Create a new PlotState from an existing state with keyword-based modifications.
"""
function PlotState(state::PlotState;
    initial_bounds=state.initial_bounds,
    current_bounds=state.current_bounds,
    auto_scale=state.auto_scale,
    cache_id=state.cache_id, # Not user managed
    drag_cursor_position=state.drag_cursor_position, # Not user managed
    is_dragging=state.is_dragging # Not user managed
)
    return PlotState(
        initial_bounds,
        current_bounds,
        auto_scale,
        cache_id,
        drag_cursor_position,
        is_dragging
    )
end

"""
Create PlotState with explicit bounds
"""
function PlotState(bounds::Rectangle; auto_scale::Bool=false, cache_id::UInt64=generate_cache_id())
    return PlotState(bounds, nothing, auto_scale, cache_id, nothing, false)
end

"""
Create PlotState with sensible defaults or initial view bounds
"""
function PlotState(;
    auto_scale::Bool=true,
    x_min::Union{Float32,Nothing}=nothing,
    x_max::Union{Float32,Nothing}=nothing,
    y_min::Union{Float32,Nothing}=nothing,
    y_max::Union{Float32,Nothing}=nothing,
    cache_id::UInt64=generate_cache_id()
)
    initial_bounds::Union{Rectangle,PartialBounds,Nothing} = nothing

    # Convert individual x_min/x_max/y_min/y_max params to initial_bounds if provided
    if !isnothing(x_min) || !isnothing(x_max) ||
       !isnothing(y_min) || !isnothing(y_max)

        # Check if we have complete bounds for a Rectangle
        if !isnothing(x_min) && !isnothing(x_max) &&
           !isnothing(y_min) && !isnothing(y_max)
            initial_bounds = Rectangle(x_min, y_min,
                x_max - x_min,
                y_max - y_min)
        else
            # Use PartialBounds for partial specification
            initial_bounds = PartialBounds(x_min, x_max, y_min, y_max)
        end
    end

    return PlotState(initial_bounds, nothing, auto_scale, cache_id, nothing, false)
end

"""
    fitted_axis_range(lo, hi) -> (lo, hi)

One axis of a fitted view: the data's own range, unless it has none to speak of. Constant data — a
range below a millionth of the values' size, which also catches a range lost to `Float32` rounding —
is widened to ±10 % of the value around it, or to ±0.5 around zero.

Relative rather than absolute, because a fixed minimum range (once 1.0) widened every axis whose data
spans less than one unit: 16 ms of audio at ±0.2 was drawn as a sliver in the middle of −0.5…0.5.
"""
function fitted_axis_range(lo::Float32, hi::Float32)::Tuple{Float32,Float32}
    scale = max(abs(lo), abs(hi))
    hi - lo > scale * 1.0f-6 && return (lo, hi)
    centre = (lo + hi) / 2
    half = scale > 0 ? 0.1f0 * scale : 0.5f0
    return (centre - half, centre + half)
end

"""
Calculate bounds from a vector of plot elements
"""
function calculate_bounds_from_elements(elements::Vector{AbstractPlotElement})::Rectangle
    if isempty(elements)
        return Rectangle(0.0f0, 0.0f0, 1.0f0, 1.0f0)  # Default bounds for empty elements
    end

    # Find overall bounds across all elements
    all_x = Float32[]
    all_y = Float32[]

    for element in elements
        min_x, max_x, min_y, max_y = as_plot_element(get_element_bounds, element)
        # Elements that return NaN (e.g. area decorations) opt out of bounds calculation
        isnan(min_x) || push!(all_x, min_x, max_x)
        isnan(min_y) || push!(all_y, min_y, max_y)
    end

    if !isempty(all_x) && !isempty(all_y)
        min_x, max_x = extrema(all_x)
        min_y, max_y = extrema(all_y)

        # Fitted to the data, however small its range — only constant data is widened.
        min_x, max_x = fitted_axis_range(min_x, max_x)
        min_y, max_y = fitted_axis_range(min_y, max_y)

        return Rectangle(
            min_x,
            min_y,
            (max_x - min_x),
            (max_y - min_y)
        )
    else
        return Rectangle(0.0f0, 0.0f0, 1.0f0, 1.0f0)  # Default bounds
    end
end

"""
Get effective bounds for plotting (considering zoom state)
Priority: current_bounds -> initial_bounds (with partial bounds support) -> auto-calculated from elements
"""
function get_effective_bounds(state::PlotState, elements::Vector{AbstractPlotElement})
    # Priority 1: Current bounds (after zoom/pan)
    if !isnothing(state.current_bounds)
        return state.current_bounds
    end

    # Priority 2: Initial bounds (user-defined)
    if !isnothing(state.initial_bounds)
        if state.initial_bounds isa Rectangle
            # Complete bounds specified
            return state.initial_bounds
        elseif state.initial_bounds isa PartialBounds
            # Partial bounds - merge with auto-calculated bounds
            auto_bounds = calculate_bounds_from_elements(elements)
            partial = state.initial_bounds

            # Extract values from auto_bounds
            auto_x_min = auto_bounds.x
            auto_y_min = auto_bounds.y
            auto_x_max = auto_x_min + auto_bounds.width
            auto_y_max = auto_y_min + auto_bounds.height

            # Use user-specified bounds where provided, auto-calculated otherwise
            final_x_min = isnothing(partial.x_min) ? auto_x_min : partial.x_min
            final_x_max = isnothing(partial.x_max) ? auto_x_max : partial.x_max
            final_y_min = isnothing(partial.y_min) ? auto_y_min : partial.y_min
            final_y_max = isnothing(partial.y_max) ? auto_y_max : partial.y_max

            return Rectangle(
                final_x_min,
                final_y_min,
                final_x_max - final_x_min,
                final_y_max - final_y_min
            )
        end
    end

    # Priority 3: Auto-calculated from elements
    return calculate_bounds_from_elements(elements)
end

"""
    marker_overhang(element) -> Float32

How far an element draws past its outermost data point, in points: a marker's radius plus its
border. Zero for anything without markers — a line ends at its last point. Marker elements answer
beside their definitions.
"""
marker_overhang(::AbstractPlotElement)::Float32 = 0.0f0

"""
    vertical_overhang(element) -> Float32

How far an element draws above its highest and below its lowest data point, in points. A marker's
overhang by default; a line answers half its width, so a trace along the top of a fitted plot is
drawn whole. Only the vertical counts for a line: it is meant to run to the left and right edges.
"""
vertical_overhang(element::AbstractPlotElement)::Float32 = marker_overhang(element)

"""
    displayed_bounds(state, elements, plot_width, plot_height) -> Rectangle

The data range a plot area of `plot_width × plot_height` points shows: `get_effective_bounds`, grown
on every side by the largest marker's overhang (`marker_overhang`), and above and below by the
largest `vertical_overhang`, when the view is fitted rather than zoomed — so a marker or a line on the
highest or lowest value is drawn whole instead of cut in half by the plot's edge. A
zoomed or panned view (`current_bounds`, or `auto_scale` switched off) is shown exactly as asked.

Everything that maps between data and the plot area — drawing, hover, zoom, pan — goes through this,
so the view does not jump by a marker's width when a zoom starts from it.
"""
function displayed_bounds(state::PlotState, elements::Vector{AbstractPlotElement},
    plot_width::Float32, plot_height::Float32)::Rectangle
    bounds = get_effective_bounds(state, elements)
    (isnothing(state.current_bounds) && state.auto_scale) || return bounds
    isempty(elements) && return bounds
    x_overhang = maximum(marker_overhang, elements)
    y_overhang = maximum(vertical_overhang, elements)
    dx = plot_width > 4 * x_overhang ? x_overhang * bounds.width / (plot_width - 2 * x_overhang) : 0.0f0
    dy = plot_height > 4 * y_overhang ? y_overhang * bounds.height / (plot_height - 2 * y_overhang) : 0.0f0
    return Rectangle(bounds.x - dx, bounds.y - dy, bounds.width + 2 * dx, bounds.height + 2 * dy)
end

"""
    reset_plot_view_bounds(state::PlotState)

Returns a copy of the PlotState with the user's zoom and pan dropped — current_bounds reset to
nothing, falling back to initial_bounds (or to fitting the data, if there are none) — and any pan
in progress forgotten. What a double-click on a plot does.
"""
function reset_plot_view_bounds(state::PlotState)
    return PlotState(state; current_bounds=nothing, auto_scale=true, drag_cursor_position=nothing, is_dragging=false)
end