"""
    Fugl.Geometry

Small fixed-size vectors, points, matrices and faces, and `Rectangle`: what Fugl used of
GeometryBasics, without StaticArrays (and through it LinearAlgebra and OpenBLAS) or EarCut_jll (and
through its `Pkg` dependency LibGit2, curl and OpenSSL). See TODO.md, "Binary size".

Every type is a concrete, immutable struct with named fields, parametric only on its element type
(`NgonFace` also on its corner count), so a `Vector` of them is packed exactly as OpenGL reads it:
`sizeof(Vec4{Float32}) == 16`, `sizeof(Mat4{Float32}) == 64`, column-major. The names are
GeometryBasics', so call sites (`Vec4{Float32}`, `Point2f`, `Mat4{Float32}`, `NgonFace{3,UInt32}`)
read the same.

Vectors, points and matrices are `AbstractArray`s: indexing, iteration, `==`, `hash`, `sum` and
printing come from Base. Arithmetic, `map` and broadcasting return the type they were given — the
first argument's kind (`Point2f - Point2f` is a `Point2f`, `Float32.(m::Mat4)` a `Mat4f`). `dot`,
`norm`, `normalize` and `cross` are this module's own; LinearAlgebra's generic ones work on these
types too, for code that loads it.
"""
module Geometry

export Vec2, Vec3, Vec4, Point2, Point3, Mat3, Mat4
export Vec2f, Vec3f, Vec4f, Point2f, Point3f, Mat3f, Mat4f
export NgonFace, Rectangle
export dot, norm, normalize, cross

# ---------------------------------------------------------------------------------------------
# Vectors and points
# ---------------------------------------------------------------------------------------------

const COMPONENT_NAMES = (:x, :y, :z, :w)
const VECTOR_KINDS = ((:Vec2, 2), (:Vec3, 3), (:Vec4, 4), (:Point2, 2), (:Point3, 3))

# `Vec2`…`Vec4` and `Point2`, `Point3`: the same struct under two names, kept apart because a
# point and a displacement are different things to the code that uses them (a `Frame3` moves a
# point and only turns a vector).
for (name, n) in VECTOR_KINDS
    fields = COMPONENT_NAMES[1:n]
    args = [Symbol(:a, i) for i in 1:n]
    @eval begin
        struct $name{T} <: AbstractVector{T}
            $((:($f::T) for f in fields)...)
            # Each component converted to `T`, as GeometryBasics does: `Vec4{Float32}(0, 0.5, 1, 1)`.
            $name{T}($(args...)) where {T} = new{T}($((:(convert(T, $a)) for a in args)...))
        end

        # Without an element type, the components' common one: `Vec2(1, 2.5) isa Vec2{Float64}`.
        $name($(args...)) = $name{promote_type($((:(typeof($a)) for a in args)...))}($(args...))

        # One number fills every component: `Vec2f(size)` scales both axes alike.
        $name{T}(s::Number) where {T} = $name{T}($((:s for _ in 1:n)...))

        $name{T}(t::NTuple{$n,Any}) where {T} = $name{T}(t...)
        $name(t::NTuple{$n,Any}) = $name(t...)

        # From any vector of the right length: another `Vec`, a `Point`, a `Vector`.
        function $name{T}(v::AbstractVector) where {T}
            length(v) == $n || throw(DimensionMismatch(string($(string(name)), " from a vector of length ", length(v))))
            i = firstindex(v)
            return $name{T}($((:(v[i+$(k - 1)]) for k in 1:n)...))
        end
        $name(v::AbstractVector{T}) where {T} = $name{T}(v)

        Base.convert(::Type{$name{T}}, v::$name{T}) where {T} = v
        Base.convert(::Type{$name{T}}, v::Union{NTuple{$n,Any},AbstractVector}) where {T} = $name{T}(v)

        Base.size(::Type{<:$name}) = ($n,)
        Base.length(::Type{<:$name}) = $n
        Base.size(::$name) = ($n,)
        Base.length(::$name) = $n
        Base.IndexStyle(::Type{<:$name}) = IndexLinear()
        Base.@propagate_inbounds function Base.getindex(v::$name, i::Int)
            @boundscheck checkbounds(v, i)
            return getfield(v, i)
        end
        Base.Tuple(v::$name) = ($((:(getfield(v, $k)) for k in 1:n)...),)

        Base.zero(::Type{$name{T}}) where {T} = $name{T}(zero(T))
        Base.zero(v::$name) = zero(typeof(v))

        kind(::$name) = $name
    end
end

const Vec2f = Vec2{Float32}
const Vec3f = Vec3{Float32}
const Vec4f = Vec4{Float32}
const Point2f = Point2{Float32}
const Point3f = Point3{Float32}

# A vector or point of two or three components, whichever kind (a 4-vector is only a `Vec4`).
const AnyVec2 = Union{Vec2,Point2}
const AnyVec3 = Union{Vec3,Point3}

# Arithmetic, component by component; the result is the first argument's kind.
for (name, n) in VECTOR_KINDS
    fields = COMPONENT_NAMES[1:n]
    same = n == 2 ? :AnyVec2 : n == 3 ? :AnyVec3 : :Vec4
    @eval begin
        Base.:+(a::$name, b::$same) = $name($((:(a.$f + b.$f) for f in fields)...))
        Base.:-(a::$name, b::$same) = $name($((:(a.$f - b.$f) for f in fields)...))
        Base.:-(a::$name) = $name($((:(-a.$f) for f in fields)...))
        Base.:*(a::$name, s::Number) = $name($((:(a.$f * s) for f in fields)...))
        Base.:*(s::Number, a::$name) = $name($((:(s * a.$f) for f in fields)...))
        Base.:/(a::$name, s::Number) = $name($((:(a.$f / s) for f in fields)...))
        Base.map(f, a::$name) = $name($((:(f(a.$c)) for c in fields)...))
        Base.map(f, a::$name, b::$same) = $name($((:(f(a.$c, b.$c)) for c in fields)...))

        "The dot product of two vectors of the same length."
        dot(a::$name, b::$same) = +($((:(a.$f * b.$f) for f in fields)...))
    end
end

# ---------------------------------------------------------------------------------------------
# Square matrices, stored as their columns
# ---------------------------------------------------------------------------------------------

# `m[row, 1] * v[1]`, then `muladd(m[row, k], v[k], …)` for the rest, as an expression.
row_product(columns, row, components) =
    foldl((sum, k) -> :(muladd(m.$(columns[k]).$row, v.$(components[k]), $sum)), 2:length(columns);
        init=:(m.$(columns[1]).$row * v.$(components[1])))

for (name, column, n) in ((:Mat3, :Vec3, 3), (:Mat4, :Vec4, 4))
    columns = [Symbol(:c, j) for j in 1:n]
    args = [Symbol(:a, k) for k in 1:n*n]
    same = n == 3 ? :AnyVec3 : :Vec4
    @eval begin
        struct $name{T} <: AbstractMatrix{T}
            $((:($c::$column{T}) for c in columns)...)
            $name{T}($(columns...)) where {T} = new{T}($(columns...))
        end

        $name($((:($c::$column{T}) for c in columns)...)) where {T} = $name{T}($(columns...))
        $name{T}($(args...)) where {T} =
            $name{T}($((:($column{T}($(args[(j-1)*n+1:j*n]...))) for j in 1:n)...))
        $name($(args...)) = $name{promote_type($((:(typeof($a)) for a in args)...))}($(args...))

        function $name{T}(m::AbstractMatrix) where {T}
            size(m) == ($n, $n) || throw(DimensionMismatch(string($(string(name)), " from a ", size(m, 1), "×", size(m, 2), " matrix")))
            i, j = firstindex(m, 1), firstindex(m, 2)
            return $name{T}($((:($column{T}($((:(m[i+$(r - 1), j+$(c - 1)]) for r in 1:n)...))) for c in 1:n)...))
        end
        $name(m::AbstractMatrix{T}) where {T} = $name{T}(m)

        Base.convert(::Type{$name{T}}, m::$name{T}) where {T} = m
        Base.convert(::Type{$name{T}}, m::AbstractMatrix) where {T} = $name{T}(m)

        Base.size(::Type{<:$name}) = ($n, $n)
        Base.length(::Type{<:$name}) = $(n * n)
        Base.size(::$name) = ($n, $n)
        Base.length(::$name) = $(n * n)
        Base.IndexStyle(::Type{<:$name}) = IndexLinear()
        Base.@propagate_inbounds function Base.getindex(m::$name, k::Int)
            @boundscheck checkbounds(m, k)
            column, row = divrem(k - 1, $n)
            return getfield(getfield(m, column + 1), row + 1)
        end

        Base.zero(::Type{$name{T}}) where {T} = $name{T}($((:(zero($column{T})) for _ in 1:n)...))
        Base.zero(m::$name) = zero(typeof(m))
        Base.one(::Type{$name{T}}) where {T} =
            $name{T}($((:(ifelse($r == $c, one(T), zero(T))) for c in 1:n for r in 1:n)...))
        Base.one(m::$name) = one(typeof(m))

        Base.:+(a::$name, b::$name) = $name($((:(a.$c + b.$c) for c in columns)...))
        Base.:-(a::$name, b::$name) = $name($((:(a.$c - b.$c) for c in columns)...))
        Base.:-(a::$name) = $name($((:(-a.$c) for c in columns)...))
        Base.:*(a::$name, s::Number) = $name($((:(a.$c * s) for c in columns)...))
        Base.:*(s::Number, a::$name) = $name($((:(s * a.$c) for c in columns)...))
        Base.:/(a::$name, s::Number) = $name($((:(a.$c / s) for c in columns)...))
        Base.map(f, a::$name) = $name($((:(map(f, a.$c)) for c in columns)...))

        # Each row by the vector, as a `muladd` chain from the first product, which is how
        # StaticArrays rounds it (bit-identical output); the result is the vector's kind.
        Base.:*(m::$name, v::$same) = kind(v)($((row_product(columns, COMPONENT_NAMES[r], COMPONENT_NAMES[1:n]) for r in 1:n)...))
        Base.:*(a::$name, b::$name) = $name($((:(a * b.$c) for c in columns)...))

        Base.transpose(m::$name) = $name($((:(m[$c, $r]) for c in 1:n for r in 1:n)...))
        Base.adjoint(m::$name{<:Real}) = transpose(m)

        kind(::$name) = $name
    end
end

@doc """
    Mat3{T}(a11, a21, a31, a12, …, a33)
    Mat4{T}(a11, a21, a31, a41, a12, …, a44)

A square matrix from its entries column by column (the order OpenGL reads it in), from its
columns (`Vec3`/`Vec4`, stored as `c1`, `c2`, …), or from any `AbstractMatrix` of that size.
""" Mat4

const Mat3f = Mat3{Float32}
const Mat4f = Mat4{Float32}

"Every vector, point and matrix kind: what arithmetic and broadcasting keep."
const GeometryArray = Union{Vec2,Vec3,Vec4,Point2,Point3,Mat3,Mat4}

Base.copy(a::GeometryArray) = a

# ---------------------------------------------------------------------------------------------
# Lengths and directions
# ---------------------------------------------------------------------------------------------

"""
    norm(v)

The Euclidean length of a vector (the Frobenius norm of a matrix): LinearAlgebra's `norm` with
`p = 2`, for any array of numbers.
"""
norm(v::GeometryArray) = sqrt(sum(abs2, v))
norm(v::AbstractArray{<:Number}) = sqrt(sum(abs2, v; init=zero(abs2(zero(eltype(v))))))

"`v` scaled to length one: by the inverse of its length, as StaticArrays does."
normalize(v::GeometryArray) = inv(norm(v)) * v

"The cross product of two 3-vectors; the result is the first argument's kind."
cross(a::AnyVec3, b::AnyVec3) = kind(a)(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)

# Base has no `isapprox` for arrays without LinearAlgebra; this is its rule, `norm(a - b)` against
# the larger norm.
function approximately(a, b, atol::Real, rtol::Real)
    axes(a) == axes(b) || return false
    difference = sqrt(sum(((x, y),) -> abs2(x - y), zip(a, b)))
    return difference <= max(atol, rtol * max(norm(a), norm(b)))
end
default_rtol(a, b, atol::Real) = atol > 0 ? 0 : Base.rtoldefault(eltype(a), eltype(b), 0)

for (A, B) in ((:GeometryArray, :GeometryArray), (:GeometryArray, :AbstractArray), (:AbstractArray, :GeometryArray))
    @eval Base.isapprox(a::$A, b::$B; atol::Real=0, rtol::Real=default_rtol(a, b, atol)) =
        approximately(a, b, atol, rtol)
end

# ---------------------------------------------------------------------------------------------
# Broadcasting
# ---------------------------------------------------------------------------------------------

"""
Broadcasting over a vector, point or matrix gives the same kind, sized as the first one among the
arguments: `Float32.(m)`, `v .* 2`, `min.(a, b)`. A result of another shape (a `Vec2` against a
2×2 `Matrix`) is an `Array`, as Base would make it.
"""
struct GeometryStyle{N} <: Broadcast.AbstractArrayStyle{N} end
GeometryStyle{M}(::Val{N}) where {M,N} = GeometryStyle{N}()

Base.BroadcastStyle(::Type{<:Union{Vec2,Vec3,Vec4,Point2,Point3}}) = GeometryStyle{1}()
Base.BroadcastStyle(::Type{<:Union{Mat3,Mat4}}) = GeometryStyle{2}()

# The kind of the first vector, point or matrix among the arguments, nested broadcasts included.
@inline argument_kind(::Any) = nothing
@inline argument_kind(a::GeometryArray) = kind(a)
@inline argument_kind(bc::Broadcast.Broadcasted) = first_kind(bc.args)
@inline first_kind(::Tuple{}) = nothing
@inline first_kind(args::Tuple) = first_kind(argument_kind(args[1]), Base.tail(args))
@inline first_kind(::Nothing, rest::Tuple) = first_kind(rest)
@inline first_kind(found, ::Tuple) = found

function Base.copy(bc::Broadcast.Broadcasted{GeometryStyle{N}}) where {N}
    K = first_kind(bc.args)
    dims = size(K)
    if map(length, axes(bc)) != dims
        return copy(Broadcast.Broadcasted{Broadcast.DefaultArrayStyle{N}}(bc.f, bc.args, bc.axes))
    end
    indices = CartesianIndices(dims)
    return K(ntuple(k -> (@inbounds bc[indices[k]]), Val(prod(dims)))...)
end

# ---------------------------------------------------------------------------------------------
# Faces
# ---------------------------------------------------------------------------------------------

"""
    NgonFace{N,T}(a, b, c, …)
    NgonFace{N,T}((a, b, c, …))

The `N` corner indices of a polygon, as an index buffer holds them: a `Vector{NgonFace{3,UInt32}}`
is a triangle list's `GL_ELEMENT_ARRAY_BUFFER`. A tuple converts, so `NgonFace{3,UInt32}[(0, 1, 2)]`
works.
"""
struct NgonFace{N,T} <: AbstractVector{T}
    corners::NTuple{N,T}
    NgonFace{N,T}(corners::NTuple{N,Any}) where {N,T} = new{N,T}(map(c -> convert(T, c), corners))
end

# Two or more corners given one by one (one alone would be taken for the tuple of them).
NgonFace{N,T}(a, b, rest::Vararg{Any,M}) where {N,T,M} = NgonFace{N,T}((a, b, rest...))

Base.convert(::Type{NgonFace{N,T}}, f::NgonFace{N,T}) where {N,T} = f
Base.convert(::Type{NgonFace{N,T}}, corners::NTuple{N,Any}) where {N,T} = NgonFace{N,T}(corners)

Base.size(::Type{<:NgonFace{N}}) where {N} = (N,)
Base.length(::Type{<:NgonFace{N}}) where {N} = N
Base.size(::NgonFace{N}) where {N} = (N,)
Base.length(::NgonFace{N}) where {N} = N
Base.IndexStyle(::Type{<:NgonFace}) = IndexLinear()
Base.@propagate_inbounds function Base.getindex(f::NgonFace, i::Int)
    @boundscheck checkbounds(f, i)
    return f.corners[i]
end
Base.Tuple(f::NgonFace) = f.corners
Base.copy(f::NgonFace) = f

# ---------------------------------------------------------------------------------------------
# Rectangles
# ---------------------------------------------------------------------------------------------

"""
    Rectangle(x, y, width, height)

An axis-aligned rectangle in `Float32`: its corner at the smallest coordinates and its extent.
"""
struct Rectangle
    x::Float32
    y::Float32
    width::Float32
    height::Float32
end

Rectangle(x::Real, y::Real, width::Real, height::Real) = Rectangle(Float32(x), Float32(y), Float32(width), Float32(height))

"The corner at the smallest coordinates."
min_corner(rect::Rectangle)::Tuple{Float32,Float32} = (rect.x, rect.y)
"The corner at the largest coordinates."
max_corner(rect::Rectangle)::Tuple{Float32,Float32} = (rect.x + rect.width, rect.y + rect.height)
"The middle of a rectangle."
center(rect::Rectangle)::Tuple{Float32,Float32} = (rect.x + rect.width / 2, rect.y + rect.height / 2)

end # module Geometry
