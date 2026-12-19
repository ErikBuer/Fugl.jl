"""
Anything a 3D plot can draw: a surface, a cloud of points, a field of arrows, a mesh.

The marker type is what makes a 3D plot's element list selective. `Plot3` is handed a
`Vector{AbstractPlotElement}` like every other plot, and anything in it that is not one of these is
ignored rather than misdrawn — a 2D line element in a 3D plot has no third coordinate to be drawn
at, and inventing one would be inventing data.
"""
abstract type AbstractPlot3Element <: AbstractPlotElement end

"""
The extent of a 3D element's value axis — the third one, whatever it means for that element.

`nothing` from an element that has nothing to say about it. Note this is not the same question as
`get_element_bounds`, which is the x/y footprint every plot element answers: a 3D element answers
both, and they are different axes.
"""
plot3_value_range(::AbstractPlot3Element)::Union{Nothing,Tuple{Float32,Float32}} = nothing

"""
    collect_plot3_primitives!(primitives, element, projection, state, style, light)

Append everything `element` draws, projected and coloured, to the shared list.

`light` is the scene's light direction in box coordinates (`surface_light_direction`), for elements
that shade; a marker or a line ignores it. Muting is the element's own business — the
plot skips a muted element before it gets here, but an element that wants to draw itself faintly
rather than not at all may still consult its own flag.

The default method draws nothing, which is what makes a plot's element list able to hold things
this plot cannot show without either erroring or inventing a position for them.
"""
collect_plot3_primitives!(primitives::Vector{Plot3Primitive}, ::AbstractPlotElement,
    ::SurfaceProjection, ::Plot3State, ::Plot3Style, ::NTuple{3,Float32}) = primitives

"""
Something a 3D plot draws in a call of its own rather than as triangles of the shared mesh — a
textured globe, whose picture is a texture the one-colour-per-vertex mesh cannot carry.

On screen a layer is drawn first in the plot's depth pass (`draw_plot3_gpu`) and must write its own
depth there, per vertex, as `surface_depth_cube` measures it. Without a depth buffer it would sort as
a whole, at `plot3_layer_depth` (`build_surface_draws`), which is exact only for something convex — a
planet, seen from outside. Anything a layer draws must also have a way to be drawn as primitives,
for the SVG and PDF backends, which have no textures (`collect_plot3_primitives!` under
`vector_output`).
"""
abstract type AbstractPlot3Layer end

"""
Bumped whenever something a plot draws arrives from the background (a globe's or a map's tile):
`Plot`'s and `Plot3`'s cache keys include it, so a plot drawn while the thing was still on its
way is drawn again.
"""
const PLOT_ASYNC_GENERATION = Threads.Atomic{Int}(0)

"""How near the viewer a layer is, in the depth the shared mesh is sorted by."""
function plot3_layer_depth end

"""Draw a layer — nothing on a backend that cannot."""
draw_plot3_layer(::RenderBackend, ::AbstractPlot3Layer, ::Mat4{Float32}) = nothing

"""
    collect_plot3_layers!(layers, element, projection, state, style, light)

Append the layers `element` draws. Most elements draw none.
"""
collect_plot3_layers!(layers::Vector{AbstractPlot3Layer}, ::AbstractPlotElement,
    ::SurfaceProjection, ::Plot3State, ::Plot3Style, ::NTuple{3,Float32}) = layers

"""
The extent a set of values covers, skipping anything non-finite, never zero-width.

Shared by the 3D elements that derive their axes from their own data rather than being told them,
and by `surface_value_range` when it gathers them.

A degenerate extent is returned **as it is**, zero-width, rather than widened here. Flat is the
normal case in three dimensions, not an edge case — a planar array has every element at z = 0, and
a linear one has every element at y = 0 as well — and how much room to give an axis that spans
nothing cannot be decided by looking at that axis alone. A metre of x against half a millimetre of
invented z is a box the data is a scratch on. `surface_axis_ranges` makes that decision, where all
three axes are in view.
"""
function plot3_finite_range(values)::Union{Nothing,Tuple{Float32,Float32}}
    low = Inf32
    high = -Inf32
    for value in values
        isfinite(value) || continue
        low = min(low, Float32(value))
        high = max(high, Float32(value))
    end
    low <= high || return nothing
    return (low, high)
end
