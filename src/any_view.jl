"""
    ViewTable

The view interface of one view type, as pointers to code compiled for that type: what
[`AnyView`](@ref) calls instead of dispatching on a value whose type is unknown.

Nothing registers here. [`view_table`](@ref) fills the table by ordinary dispatch when a view is
wrapped: each entry is a `@cfunction` of a small forwarding function (`table_measure`, ...)
specialized for the view's type, which calls whatever method of `measure` that type has —
its own, or the `AbstractView` fallback. A new view defines its methods as before.
"""
struct ViewTable
    interpret_view::Ptr{Cvoid}
    detect_click::Ptr{Cvoid}
    measure::Ptr{Cvoid}
    measure_width::Ptr{Cvoid}
    measure_height::Ptr{Cvoid}
    preferred_width::Ptr{Cvoid}
    preferred_height::Ptr{Cvoid}
    layout_weight::Ptr{Cvoid}
end

"""
    AnyView(view)

Any view, behind one concrete type: how containers store their children.

A field typed `AbstractView` holds a value whose type is only known at run time, and every call on
it is a dynamic dispatch, which `juliac --trim` cannot compile. An `AnyView` keeps the view
together with a [`ViewTable`](@ref) built while its type is still known, and its methods call
through that table.

Containers convert their children themselves, so user code rarely names it. Where it does is a
list of children of different types, built at run time:

```julia
rows = AnyView[TextLabel("Name"), TextButton("Save"; on_click=save)]
Column(rows)
```

(`AbstractView[...]` works too, but in a trimmed program that converts each child by dynamic
dispatch.) A list of one type, like `[TextLabel("row \$i") for i in 1:n]`, needs nothing.
"""
struct AnyView <: AbstractView
    view::Any
    table::ViewTable
end

AnyView(view::V) where {V<:AbstractView} = AnyView(view, view_table(V))
AnyView(view::AnyView) = view

Base.convert(::Type{AnyView}, view::AbstractView) = AnyView(view)
Base.convert(::Type{AnyView}, view::AnyView) = view

"""
    any_views(children)::Vector{AnyView}

`children` — a vector or a tuple of views — as `AnyView`s, each wrapped where its type is known
(a tuple of views has every type in its own type; so does a vector of one view type).
"""
any_views(children::Tuple) = AnyView[map(AnyView, children)...]
any_views(children::AbstractVector{<:AbstractView}) = AnyView[AnyView(child) for child in children]

# The forwarding functions the table points at. Each converts the result to the one type the
# table promises, so a method returning a `Float64` cannot corrupt the call.
table_interpret_view(view, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size) =
    (interpret_view(view, x, y, width, height, projection_matrix, cursor_position, window_size); nothing)
table_detect_click(view, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Any =
    detect_click(view, input_state, x, y, width, height, parent_z)::Union{ClickResult,Nothing}
table_measure(view) = (size = measure(view); (Float32(size[1]), Float32(size[2])))
table_measure_width(view, available_height::Float32) = Float32(measure_width(view, available_height))
table_measure_height(view, available_width::Float32) = Float32(measure_height(view, available_width))
table_preferred_width(view) = Bool(preferred_width(view))
table_preferred_height(view) = Bool(preferred_height(view))
table_layout_weight(view) = Float32(layout_weight(view))

"""
    view_table(V)::ViewTable

The [`ViewTable`](@ref) of view type `V`. Each `@cfunction` names `V` in its argument types, so
it is compiled for `V`; `Ref{V}` is how a boxed view arrives (as the `Any` it is passed as).
`InputState` is mutable and arrives the same way, as a reference rather than a copy.
"""
function view_table(::Type{V}) where {V<:AbstractView}
    return ViewTable(
        @cfunction(table_interpret_view, Cvoid,
            (Ref{V}, Float32, Float32, Float32, Float32, Mat4{Float32}, Point2f, Size)),
        @cfunction(table_detect_click, Any,
            (Ref{V}, Ref{InputState}, Float32, Float32, Float32, Float32, Int32)),
        @cfunction(table_measure, Tuple{Float32,Float32}, (Ref{V},)),
        @cfunction(table_measure_width, Float32, (Ref{V}, Float32)),
        @cfunction(table_measure_height, Float32, (Ref{V}, Float32)),
        @cfunction(table_preferred_width, Bool, (Ref{V},)),
        @cfunction(table_preferred_height, Bool, (Ref{V},)),
        @cfunction(table_layout_weight, Float32, (Ref{V},)),
    )
end

# A view built during precompilation and kept in a global would come back with null pointers.
@noinline function null_view_table(view::AnyView)
    error("An AnyView was stored during precompilation, which empties its table. Build views " *
          "in the UI function, or keep the view itself and wrap it when it is used.")
end

@inline function table_entry(view::AnyView, entry::Symbol)::Ptr{Cvoid}
    pointer = getfield(view.table, entry)
    pointer == C_NULL && null_view_table(view)
    return pointer
end

# The interface, called through the table.

function interpret_view(view::AnyView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    ccall(table_entry(view, :interpret_view), Cvoid,
        (Any, Float32, Float32, Float32, Float32, Mat4{Float32}, Point2f, Size),
        view.view, x, y, width, height, projection_matrix, cursor_position, window_size)
    return nothing
end

function detect_click(view::AnyView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    return ccall(table_entry(view, :detect_click), Any,
        (Any, Any, Float32, Float32, Float32, Float32, Int32),
        view.view, input_state, x, y, width, height, parent_z)::Union{ClickResult,Nothing}
end

measure(view::AnyView)::Tuple{Float32,Float32} =
    ccall(table_entry(view, :measure), Tuple{Float32,Float32}, (Any,), view.view)
measure_width(view::AnyView, available_height::Float32)::Float32 =
    ccall(table_entry(view, :measure_width), Float32, (Any, Float32), view.view, available_height)
measure_height(view::AnyView, available_width::Float32)::Float32 =
    ccall(table_entry(view, :measure_height), Float32, (Any, Float32), view.view, available_width)
preferred_width(view::AnyView)::Bool =
    ccall(table_entry(view, :preferred_width), Bool, (Any,), view.view)
preferred_height(view::AnyView)::Bool =
    ccall(table_entry(view, :preferred_height), Bool, (Any,), view.view)
layout_weight(view::AnyView)::Float32 =
    ccall(table_entry(view, :layout_weight), Float32, (Any,), view.view)

# Wrapping a view can happen inside code the table points at — a composite that builds a `Column`
# while it draws. To inference that is a recursion through `view_table`, and past a depth it stops
# following it: a trimmed program then lacks the code. The recursion is bounded (views are not
# built from themselves forever), so it is told not to limit it.
let dont_limit = (args...) -> true
    for f in (AnyView, view_table, any_views, table_interpret_view, table_detect_click, table_measure,
            table_measure_width, table_measure_height, table_preferred_width, table_preferred_height,
            table_layout_weight)
        for method in methods(f)
            method.recursion_relation = dont_limit
        end
    end
end
