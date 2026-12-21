"""
A surface z(x, y) sampled on a regular grid — one of the things a 3D plot draws, alongside
`Scatter3Element` and `Vector3Element` (see `plot3_element.jl`).

`z` is indexed `z[x, y]`: the **first** index runs along x and the second along y, which is the
convention `HeatmapElement` is drawn with (its matrix is uploaded as a texture, and a column-major
Julia matrix lands with its first dimension across). So the same matrix can be shown flat or in
relief without being transposed, and `x_range`/`y_range` are the extents the two dimensions are
spread over, ends inclusive.

`value_range` is what the colormap is stretched across; it defaults to the finite extent of the data
and is worth setting explicitly whenever several surfaces are to be compared, since otherwise each
one's colours mean something different.

`show_mesh` is this surface's own say in whether its facets are outlined; the plot's
`Plot3State.show_mesh` still turns every surface's off at once, so a facet is outlined only when
both say so.
"""
struct SurfaceElement <: AbstractPlot3Element
    z::Matrix{Float32}
    x_range::Tuple{Float32,Float32}
    y_range::Tuple{Float32,Float32}
    value_range::Tuple{Float32,Float32}
    colormap::Symbol
    show_mesh::Bool
    label::String
    muted::Bool
    hovered::Bool
end

function SurfaceElement(z::AbstractMatrix{<:Real};
    x_range::Tuple{Real,Real}=(1, size(z, 1)),
    y_range::Tuple{Real,Real}=(1, size(z, 2)),
    value_range::Union{Nothing,Tuple{Real,Real}}=nothing,
    colormap::Symbol=:viridis,
    show_mesh::Bool=true,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)::SurfaceElement
    data = Matrix{Float32}(z)

    # NaN-skipping, and a flat surface still gets a range: a constant matrix would otherwise
    # normalize every facet by zero and come out as whatever colour `0/0` lands on.
    resolved_range = if value_range === nothing
        low, high = finite_extrema(vec(data))
        isnan(low) ? (0.0f0, 1.0f0) : (low == high ? (low, low + 1.0f0) : (low, high))
    else
        (Float32(value_range[1]), Float32(value_range[2]))
    end

    return SurfaceElement(data,
        (Float32(x_range[1]), Float32(x_range[2])),
        (Float32(y_range[1]), Float32(y_range[2])),
        resolved_range, colormap, show_mesh, label, muted, hovered)
end

"""
Copy-constructor: rebuild with selected fields replaced.
"""
function SurfaceElement(elem::SurfaceElement;
    z=elem.z,
    x_range=elem.x_range,
    y_range=elem.y_range,
    value_range=elem.value_range,
    colormap=elem.colormap,
    show_mesh=elem.show_mesh,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)::SurfaceElement
    return SurfaceElement(z, x_range, y_range, value_range, colormap, show_mesh, label, muted, hovered)
end

toggle_mute(elem::SurfaceElement) = SurfaceElement(elem; muted=(!elem.muted))
toggle_hover(elem::SurfaceElement) = SurfaceElement(elem; hovered=(!elem.hovered))

"""
The footprint the surface occupies, for the shared auto-scaling. Its heights are not in here: this
is the x/y question every plot element answers, and a surface's third axis is asked for separately
(`surface_value_range`).
"""
get_element_bounds(element::SurfaceElement)::Tuple{Float32,Float32,Float32,Float32} =
    (element.x_range[1], element.x_range[2], element.y_range[1], element.y_range[2])

"""
    surface_sample_indices(count, max_count) -> Vector{Int}

Which samples along one axis of a surface are actually drawn.

Strided, and always including the last index however the stride divides: dropping the far edge of a
surface shortens the thing the axis says it spans, which is a picture that disagrees with its own
frame. See `SURFACE_DEFAULT_MAX_CELLS` for why a cap exists at all.
"""
function surface_sample_indices(count::Int, max_count::Int)::Vector{Int}
    count <= 0 && return Int[]
    count <= max_count && return collect(1:count)

    stride = cld(count - 1, max_count)
    indices = collect(1:stride:count)
    last(indices) == count || push!(indices, count)
    return indices
end

"""
Position of sample `index` of `count` along `range`, ends inclusive. A single sample sits at the
start of the range rather than dividing by zero.
"""
function surface_sample_position(range::Tuple{Float32,Float32}, index::Int, count::Int)::Float32
    count <= 1 && return range[1]
    return range[1] + (range[2] - range[1]) * Float32(index - 1) / Float32(count - 1)
end

"""
The extent of the value axis a surface contributes — the heights it was told to colour across.

Deliberately `value_range` rather than the extrema of `z`: a surface that has been given an
explicit range so it can be compared with another must scale the box by that range too, or the two
pictures agree about colour and disagree about height.
"""
plot3_value_range(element::SurfaceElement)::Union{Nothing,Tuple{Float32,Float32}} = element.value_range

"""
The extent of the plot's z axis: what every 3D element in it covers between them. `nothing` when
nothing in the list has anything finite to contribute, which is a plot that draws its frame and no
relief.

Asked through `plot3_value_range`, so a scatter's heights and a surface's relief scale the same
axis — the alternative is a cloud of points drawn against a box that does not contain it.
"""
function surface_value_range(elements::Vector{<:AbstractPlotElement})::Union{Nothing,Tuple{Float32,Float32}}
    low = Inf32
    high = -Inf32
    for element in elements
        element isa AbstractPlot3Element || continue
        plot_element_muted(element) && continue
        range = as_plot3_element(plot3_value_range, element)
        range === nothing && continue
        low = min(low, range[1])
        high = max(high, range[2])
    end
    low <= high || return nothing
    # Zero-width is passed through, not widened here — see `surface_axis_ranges`, which is where an
    # axis that spans nothing is given room proportionate to the axes that do.
    return (low, high)
end
