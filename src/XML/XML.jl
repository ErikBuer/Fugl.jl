# XML.jl 0.3.8 (Josh Day and contributors, MIT, License.md), moved into Fugl as `Fugl.XML` so that
# Fugl's SVG reader and what Buer builds and writes with it compile under `juliac --trim`. Reading is
# as it was. The changes are marked "For `juliac --trim`"; what they build and write is what 0.3.8 did.
module XML

using Mmap
using OrderedCollections: OrderedDict
# For `juliac --trim`: warnings go to Fugl's log; a logging macro's record is dropped by a trimmed program.
using ..AppLog: log_warning

export
    # Core Types:
    Node, LazyNode,
    # Interface:
    children, nodetype, tag, attributes, value, is_simple, simplevalue, simple_value,
    # Extended Interface for LazyNode:
    parent, depth, next, prev

#-----------------------------------------------------------------------------# escape/unescape
const escape_chars = ('&' => "&amp;", '<' => "&lt;", '>' => "&gt;", "'" => "&apos;", '"' => "&quot;")
function unescape(x::AbstractString)
    result = x
    for (pat, r) in reverse.(escape_chars)
        result = replace(result, pat => r)
    end
    return result
end
function escape(x::String)
    result = replace(x, r"&(?!amp;|quot;|apos;|gt;|lt;)" => "&amp;")
    for (pat, r) in escape_chars[2:end]
        result = replace(result, pat => r)
    end
    return result
end

#-----------------------------------------------------------------------------# NodeType
"""
    NodeType:
    - Document                  # prolog & root Element
    - DTD                       # <!DOCTYPE ...>
    - Declaration               # <?xml attributes... ?>
    - ProcessingInstruction    # <?NAME attributes... ?>
    - Comment                   # <!-- ... -->
    - CData                     # <![CData[...]]>
    - Element                   # <NAME attributes... > children... </NAME>
    - Text                      # text

NodeTypes can be used to construct XML.Nodes:

    Document(children...)
    DTD(value)
    Declaration(; attributes)
    ProcessingInstruction(tag, attributes)
    Comment(text)
    CData(text)
    Element(tag, children...; attributes)
    Text(text)
"""
@enum(NodeType, CData, Comment, Declaration, Document, DTD, Element, ProcessingInstruction, Text)


#-----------------------------------------------------------------------------# includes
include("raw.jl")
include("dtd.jl")

abstract type AbstractXMLNode end

#-----------------------------------------------------------------------------# LazyNode
"""
    LazyNode(file::AbstractString)
    LazyNode(data::XML.Raw)

A Lazy representation of an XML node.
"""
mutable struct LazyNode <: AbstractXMLNode
    raw::Raw
    tag::Union{Nothing,String}
    attributes::Union{Nothing,OrderedDict{String,String}}
    value::Union{Nothing,String}
end
LazyNode(raw::Raw) = LazyNode(raw, nothing, nothing, nothing)

function Base.getproperty(o::LazyNode, x::Symbol)
    x === :raw && return getfield(o, :raw)
    x === :nodetype && return nodetype(o.raw)
    x === :tag && return isnothing(getfield(o, x)) ? setfield!(o, x, tag(o.raw)) : getfield(o, x)
    x === :attributes && return isnothing(getfield(o, x)) ? setfield!(o, x, attributes(o.raw)) : getfield(o, x)
    x === :value && return isnothing(getfield(o, x)) ? setfield!(o, x, value(o.raw)) : getfield(o, x)
    x === :depth && return depth(o.raw)
    x === :children && return LazyNode.(children(o.raw))
    error("type LazyNode has no field $(x)")
end
Base.propertynames(o::LazyNode) = (:raw, :nodetype, :tag, :attributes, :value, :depth, :children)

Base.show(io::IO, o::LazyNode) = _show_node(io, o)

Base.read(io::IO, ::Type{LazyNode}) = LazyNode(read(io, Raw))
Base.read(filename::AbstractString, ::Type{LazyNode}) = LazyNode(read(filename, Raw))
Base.parse(x::AbstractString, ::Type{LazyNode}) = LazyNode(parse(x, Raw))

children(o::LazyNode) = LazyNode.(children(o.raw))
parent(o::LazyNode) = LazyNode(parent(o.raw))
depth(o::LazyNode) = depth(o.raw)

Base.IteratorSize(::Type{LazyNode}) = Base.SizeUnknown()
Base.eltype(::Type{LazyNode}) = LazyNode

function Base.iterate(o::LazyNode, state=o)
    n = next(state)
    return isnothing(n) ? nothing : (n, n)
end

function next(o::LazyNode)
    n = next(o.raw)
    isnothing(n) && return nothing
    n.type === RawElementClose ? next(LazyNode(n)) : LazyNode(n)
end
function prev(o::LazyNode)
    n = prev(o.raw)
    isnothing(n) && return nothing
    n.type === RawElementClose ? prev(LazyNode(n)) : LazyNode(n)
end

#-----------------------------------------------------------------------------# Node
"""
    Node(nodetype, tag, attributes, value, children)
    Node(node::Node; kw...)  # copy node with keyword overrides
    Node(node::LazyNode)  # un-lazy the LazyNode

A representation of an XML DOM node.  For simpler construction, use `(::NodeType)(args...)`
"""
struct Node <: AbstractXMLNode
    nodetype::NodeType
    tag::Union{Nothing,String}
    attributes::Union{Nothing,OrderedDict{String,String}}
    value::Union{Nothing,String}
    children::Union{Nothing,Vector{Node}}

    function Node(nodetype::NodeType, tag=nothing, attributes=nothing, value=nothing, children=nothing)
        new(nodetype,
            isnothing(tag) ? nothing : string(tag),
            node_attributes(attributes),
            isnothing(value) ? nothing : string(value),
            node_children(children)
        )
    end
end

# For `juliac --trim`: the attributes and children a `Node` is built with, converted by methods rather
# than by a generator (whose `OrderedDict` came out `{Any,Any}` even with no attributes) and
# `map(Node, …)` over a `Vector{Any}`. A `Node` child is taken as it is, not copied.
node_attributes(::Nothing) = nothing
function node_attributes(attributes)::OrderedDict{String,String}
    converted = OrderedDict{String,String}()
    for (key, value) in pairs(attributes)
        converted[string(key)] = string(value)
    end
    return converted
end

node_child(child::Node) = child
node_child(child) = Node(child)

node_children(::Nothing) = nothing
node_children(child::Node) = Node[child]
node_children(children::Vector{Node}) = children
function node_children(children::Union{AbstractVector,Tuple})::Vector{Node}
    converted = Node[]
    for child in children
        push!(converted, node_child(child))
    end
    return converted
end
node_children(child) = Node[Node(child)]

function Node(o::Node, x...; kw...)
    # For `juliac --trim`: the merge and the children typed (0.3.8 merged into an untyped dictionary).
    attrs = merge(node_attributes(kw), isnothing(o.attributes) ? OrderedDict{String,String}() : o.attributes)
    children = isempty(x) ? o.children : vcat(isnothing(o.children) ? Node[] : o.children, node_children(x))
    Node(o.nodetype, o.tag, attrs, o.value, children)
end

function Node(node::LazyNode)
    nodetype = node.nodetype
    tag = node.tag
    attributes = node.attributes
    value = node.value
    c = XML.children(node)
    Node(nodetype, tag, attributes, value, isempty(c) ? nothing : map(Node, c))
end

Node(data::Raw) = Node(LazyNode(data))

# Anything that's not Vector{UInt8} or a (Lazy)Node is converted to a Text Node
Node(x) = Node(Text, nothing, nothing, string(x), nothing)

h(tag::Union{Symbol,String}, children...; kw...) = Node(Element, tag, kw, nothing, children)
Base.getproperty(::typeof(h), tag::Symbol) = h(tag)
(o::Node)(children...; kw...) = Node(o, Node.(children)...; kw...)

# NOT in-place for Text Nodes
function escape!(o::Node, warn::Bool=true)
    if o.nodetype == Text
        # For `juliac --trim`: through Fugl's log, not `@warn`.
        warn && log_warning("escape!() called on a Text Node creates a new node.")
        return Text(escape(o.value))
    end
    isnothing(o.children) && return o
    map!(x -> escape!(x, false), o.children, o.children)
    o
end
function unescape!(o::Node, warn::Bool=true)
    if o.nodetype == Text
        # For `juliac --trim`: through Fugl's log, not `@warn`.
        warn && log_warning("unescape!() called on a Text Node creates a new node.")
        return Text(unescape(o.value))
    end
    isnothing(o.children) && return o
    map!(x -> unescape!(x, false), o.children, o.children)
    o
end


Base.read(filename::AbstractString, ::Type{Node}) = Node(read(filename, Raw))
Base.read(io::IO, ::Type{Node}) = Node(read(io, Raw))
Base.parse(x::AbstractString, ::Type{Node}) = Node(parse(x, Raw))

Base.setindex!(o::Node, val, i::Integer) = o.children[i] = Node(val)
Base.push!(a::Node, b::Node) = push!(a.children, b)
Base.pushfirst!(a::Node, b::Node) = pushfirst!(a.children, b)

Base.setindex!(o::Node, val, key::AbstractString) = (o.attributes[key] = string(val))
Base.getindex(o::Node, val::AbstractString) = o.attributes[val]
Base.haskey(o::Node, key::AbstractString) = isnothing(o.attributes) ? false : haskey(o.attributes, key)
Base.keys(o::Node) = isnothing(o.attributes) ? () : keys(o.attributes)

Base.show(io::IO, o::Node) = _show_node(io, o)

#-----------------------------------------------------------------------------# Node Constructors
# For `juliac --trim`: the arguments are handed on as one tuple. Julia compiles a method taking `args...`
# for any number of them (`Tuple{String, Vararg{Any}}` for `Element(tag, child, child)`), and nothing
# done with such a tuple resolves; a tuple argument is compiled for its own type.
(T::NodeType)(args...; attr...) = node_of_type(T, args, attr)

function node_of_type(T::NodeType, args::Tuple, attr)
    if T === Document
        !isempty(attr) && error("Document nodes do not have attributes.")
        Node(T, nothing, nothing, nothing, args)
    elseif T === DTD
        !isempty(attr) && error("DTD nodes only accept a value.")
        length(args) == 1 || error("DTD nodes only accept a value.")
        Node(T, nothing, nothing, args[1])
    elseif T === Declaration
        !isempty(args) && error("Declaration nodes only accept attributes")
        Node(T, nothing, attr)
    elseif T === ProcessingInstruction
        length(args) == 1 || error("ProcessingInstruction nodes require a tag and attributes.")
        Node(T, args[1], attr)
    elseif T === Comment
        !isempty(attr) && error("Comment nodes do not have attributes.")
        length(args) == 1 || error("Comment nodes only accept a single input.")
        Node(T, nothing, nothing, args[1])
    elseif T === CData
        !isempty(attr) && error("CData nodes do not have attributes.")
        length(args) == 1 || error("CData nodes only accept a single input.")
        Node(T, nothing, nothing, args[1])
    elseif T === Text
        !isempty(attr) && error("Text nodes do not have attributes.")
        length(args) == 1 || error("Text nodes only accept a single input.")
        Node(T, nothing, nothing, args[1])
    elseif T === Element
        children = Node[]
        for i in 2:length(args)
            push!(children, node_child(args[i]))
        end
        Node(T, args[1], attr, nothing, children)
    else
        error("Unreachable reached while trying to create a Node via (::NodeType)(args...; kw...).")
    end
end

# For `juliac --trim`, an addition to 0.3.8: `Element(tag, children; attributes...)` with the children
# as one vector. Spreading a vector into the arguments (`Element(tag, children...)`) leaves their count
# to run time, which does not trim; in 0.3.8 a vector given as a child became a text node of it printed.
function (T::NodeType)(tag::AbstractString, children::Vector{Node}; attr...)
    T === Element || error("Only Element nodes take a tag and a vector of children.")
    return Node(T, tag, attr, nothing, children)
end

#-----------------------------------------------------------------------------# !!! common !!!
# Everything below here is common to all data structures


#-----------------------------------------------------------------------------# interface fallbacks
nodetype(o) = o.nodetype
tag(o) = o.tag
attributes(o) = o.attributes
value(o) = o.value
children(o::T) where {T} = isnothing(o.children) ? () : o.children

depth(o) = missing
parent(o) = missing
next(o) = missing
prev(o) = missing

is_simple(o) = nodetype(o) == Element && (isnothing(attributes(o)) || isempty(attributes(o))) &&
    length(children(o)) == 1 && nodetype(only(o)) in (Text, CData)

simple_value(o) = is_simple(o) ? value(only(o)) : error("`XML.simple_value` is only defined for simple nodes.")

Base.@deprecate_binding simplevalue simple_value

#-----------------------------------------------------------------------------# nodes_equal
function nodes_equal(a, b)
    out = XML.tag(a) == XML.tag(b)
    out &= XML.nodetype(a) == XML.nodetype(b)
    out &= XML.attributes(a) == XML.attributes(b)
    out &= XML.value(a) == XML.value(b)
    out &= length(XML.children(a)) == length(XML.children(b))
    out &= all(nodes_equal(ai, bi) for (ai, bi) in zip(XML.children(a), XML.children(b)))
    return out
end

Base.:(==)(a::AbstractXMLNode, b::AbstractXMLNode) = nodes_equal(a, b)

#-----------------------------------------------------------------------------# parse
Base.parse(::Type{T}, str::AbstractString) where {T<:AbstractXMLNode} = parse(str, T)

#-----------------------------------------------------------------------------# indexing
Base.getindex(o::Union{Raw,AbstractXMLNode}) = o
Base.getindex(o::Union{Raw,AbstractXMLNode}, i::Integer) = children(o)[i]
Base.getindex(o::Union{Raw,AbstractXMLNode}, ::Colon) = children(o)
Base.lastindex(o::Union{Raw,AbstractXMLNode}) = lastindex(children(o))

Base.only(o::Union{Raw,AbstractXMLNode}) = only(children(o))

Base.length(o::AbstractXMLNode) = length(children(o))

#-----------------------------------------------------------------------------# printing
function _show_node(io::IO, o)
    printstyled(io, typeof(o), ' '; color=:light_black)
    !ismissing(depth(o)) && printstyled(io, "(depth=", depth(o), ") ", color=:light_black)
    printstyled(io, nodetype(o), ; color=:light_green)
    if o.nodetype === Text
        printstyled(io, ' ', repr(value(o)))
    elseif o.nodetype === Element
        printstyled(io, " <", tag(o), color=:light_cyan)
        _print_attrs(io, o; color=:light_yellow)
        printstyled(io, '>', color=:light_cyan)
        _print_n_children(io, o)
    elseif o.nodetype === DTD
        printstyled(io, " <!DOCTYPE "; color=:light_cyan)
        printstyled(io, value(o), color=:light_black)
        printstyled(io, '>', color=:light_cyan)
    elseif o.nodetype === Declaration
        printstyled(io, " <?xml", color=:light_cyan)
        _print_attrs(io, o; color=:light_yellow)
        printstyled(io, "?>", color=:light_cyan)
    elseif o.nodetype === ProcessingInstruction
        printstyled(io, " <?", tag(o), color=:light_cyan)
        _print_attrs(io, o; color=:light_yellow)
        printstyled(io, "?>", color=:light_cyan)
    elseif o.nodetype === Comment
        printstyled(io, " <!--", color=:light_cyan)
        printstyled(io, value(o), color=:light_black)
        printstyled(io, "-->", color=:light_cyan)
    elseif o.nodetype === CData
        printstyled(io, " <![CData[", color=:light_cyan)
        printstyled(io, value(o), color=:light_black)
        printstyled(io, "]]>", color=:light_cyan)
    elseif o.nodetype === Document
        _print_n_children(io, o)
    elseif o.nodetype === UNKNOWN
        printstyled(io, "Unknown", color=:light_cyan)
        _print_n_children(io, o)
    else
        error("Unreachable reached")
    end
end

function _print_attrs(io::IO, o; color=:normal)
    attr = attributes(o)
    isnothing(attr) && return nothing
    # For `juliac --trim`: a piece per `print`. 0.3.8 printed the seven in one, Base's variadic `print`,
    # which a build that has compiled it for other arguments leaves to run time. What is written is the same.
    for (k, v) in attr
        print(io, ' ')
        print(io, k)
        print(io, "=\"")
        print(io, v)
        print(io, '"')
    end
end
function _print_n_children(io::IO, o::Node)
    n = length(children(o))
    text = n == 0 ? "" : n == 1 ? " (1 child)" : " ($n children)"
    printstyled(io, text, color=:light_black)
end
_print_n_children(io::IO, o) = nothing

#-----------------------------------------------------------------------------# write_xml
write(x; kw...) = (io=IOBuffer(); write(io, x; kw...); String(take!(io)))

write(filename::AbstractString, x; kw...) = open(io -> write(io, x; kw...), filename, "w")

# For `juliac --trim`: indentation printed by a loop. 0.3.8 built it with `^`, which does not compile.
function print_padding(io::IO, count::Int)
    for _ in 1:count
        print(io, ' ')
    end
    return nothing
end

# For `juliac --trim`: a node's children written in a plain loop, a method per kind of children (a
# `Node`'s are a `Vector{Node}`, or `()` for none). 0.3.8 wrote them in a `foreach` closure calling
# `write` back, which the trim verifier could not resolve. What is written is the same.
function write_children(io::IO, children::AbstractVector, ctx::Vector{Bool}, indentsize::Int, depth::Int)
    for child in children
        write(io, child, ctx; indentsize, depth)
        !ctx[end] && println(io)
    end
    return nothing
end
write_children(::IO, ::Tuple{}, ::Vector{Bool}, ::Int, ::Int) = nothing

function write(io::IO, x, ctx::Vector{Bool}=[false]; indentsize::Int=2, depth::Int=1)
    nodetype = XML.nodetype(x)
    tag = XML.tag(x)
    value = XML.value(x)
    children = XML.children(x)

    padding = indentsize * max(0, depth - 1)
    !ctx[end] && print_padding(io, padding)

    if nodetype === Text
        print(io, value)

    elseif nodetype === Element
        # For `juliac --trim`: the tag narrowed to the `String` an element always has, and only strings
        # and characters printed. `XML.tag` is `Union{Nothing,String}`, and a `print` with a `Nothing`
        # among its arguments is left to run time. What is written is 0.3.8's.
        element_tag = tag::String
        push!(ctx, ctx[end])
        update_ctx!(ctx, x)
        print(io, '<')
        print(io, element_tag)
        _print_attrs(io, x)
        isempty(children) && print(io, '/')
        print(io, '>')
        if !isempty(children)
            if length(children) == 1 && XML.nodetype(only(children)) === Text
                write(io, only(children), ctx; indentsize=0)
            else
                !ctx[end] && println(io)
                write_children(io, children, ctx, indentsize, depth + 1)  # For `juliac --trim`
                !ctx[end] && print_padding(io, padding)
            end
            print(io, "</")
            print(io, element_tag)
            print(io, '>')
        end
        pop!(ctx)

    elseif nodetype === DTD
        # For `juliac --trim`: a piece per `print`, as the attributes are; `value` is `Union{Nothing,String}`.
        print(io, "<!DOCTYPE ")
        print(io, value)
        print(io, '>')

    elseif nodetype === Declaration
        print(io, "<?xml")
        _print_attrs(io, x)
        print(io, "?>")

    elseif nodetype === ProcessingInstruction
        # For `juliac --trim`: the target narrowed to its `String`, as an element's tag is above.
        print(io, "<?")
        print(io, tag::String)
        _print_attrs(io, x)
        print(io, "?>")

    elseif nodetype === Comment
        print(io, "<!--")
        print(io, value)
        print(io, "-->")

    elseif nodetype === CData
        print(io, "<![CData[")
        print(io, value)
        print(io, "]]>")

    elseif nodetype === Document
        write_children(io, children, ctx, indentsize, 1)  # For `juliac --trim`

    else
        error("Unreachable case reached during XML.write")
    end

end

end # module XML
