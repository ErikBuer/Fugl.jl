# Calls on a plot element whose type is only known as `AbstractPlotElement`.
#
# Included after every element type is defined: the 2D ones, the 3D ones and the map's.

"""
The plot element types a 2D `Plot` draws, in the order `as_plot_element` asks for them.
"""
const PLOT2_ELEMENT_TYPES = (LinePlotElement, ScatterPlotElement, StemPlotElement, XAreaElement, YAreaElement,
    RectanglesPlotElement, PlotTextElement, VerticalColorbar, HorizontalColorbar, BusPlotElement, HeatmapElement,
    MeshPlotElement, VectorPlotElement, MapTilesElement)

"""
The element types a `Plot3` draws, in the order `as_plot3_element` asks for them.
"""
const PLOT3_ELEMENT_TYPES = (SurfaceElement, PatternElement, Scatter3Element, Vector3Element, Line3Element,
    Mesh3Element, GlobeElement)

"""
    as_plot_element(f, element)

`f(element)`, called with `element` as its own type. A plot holds its elements as
`AbstractPlotElement`, and a call on one would be a dispatch at run time, which `juliac --trim`
cannot compile. The element types are Fugl's own, so this asks which one `element` is, one after
another, and each call is static — the same as `Math.as_node_type` does for formula nodes. A new
element type goes into `PLOT2_ELEMENT_TYPES` or `PLOT3_ELEMENT_TYPES`; one in neither is an error.
"""
function as_plot_element end

"""
    as_plot3_element(f, element)

`as_plot_element` for a 3D plot's elements only, for a function only they have methods of.
"""
function as_plot3_element end

@eval function as_plot_element(f::F, @nospecialize(element::AbstractPlotElement)) where {F}
    $([:(element isa $T && return f(element)) for T in (PLOT2_ELEMENT_TYPES..., PLOT3_ELEMENT_TYPES...)]...)
    throw(ArgumentError("a plot element type missing from PLOT2_ELEMENT_TYPES and PLOT3_ELEMENT_TYPES"))
end

@eval function as_plot3_element(f::F, @nospecialize(element::AbstractPlot3Element)) where {F}
    $([:(element isa $T && return f(element)) for T in PLOT3_ELEMENT_TYPES]...)
    throw(ArgumentError("a 3D plot element type missing from PLOT3_ELEMENT_TYPES"))
end

# The fields every element type has, read without asking which type it is.

"""Whether `element` is muted."""
plot_element_muted(@nospecialize(element::AbstractPlotElement))::Bool = getfield(element, :muted)::Bool

"""Whether `element` is hovered (in a legend)."""
plot_element_hovered(@nospecialize(element::AbstractPlotElement))::Bool = getfield(element, :hovered)::Bool

"""`element`'s name in a legend; empty for none."""
plot_element_label(@nospecialize(element::AbstractPlotElement))::String = getfield(element, :label)::String

"""
    plot_elements_identity_hash(elements) -> UInt

The elements' `Base.hash`es together: by identity for the arrays they hold, which is cheap and what
a plot whose geometry has keys of its own wants (`plot3_geometry_key`). `plot_elements_hash` is the
one by content.
"""
function plot_elements_identity_hash(elements::Vector{<:AbstractPlotElement})::UInt
    h = hash(length(elements))
    for element in elements
        h = hash(as_plot_element(hash, element)::UInt, h)
    end
    return h
end

# A 3D element in a 2D plot is left out, as a 2D element in a 3D plot is.
draw_plot_element_culled(::AbstractPlot3Element, ::Function, ::PlotTransform, ::Mat4{Float32}, ::PlotStyle,
    ::Rectangle) = nothing
