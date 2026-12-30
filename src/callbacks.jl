"""
    Callback{R,Args}(f)

`f` behind a fixed signature: called with arguments of the types in `Args`, it returns an `R`.

View structs store callbacks as `Callback`s rather than `::Function`. The signature is pinned when
the view is built, so calling the callback is a call the compiler can see. That is what
`juliac --trim` needs: a callback stored as a `Function` is a call on a value whose type is only
known at run time, and a trimmed program has no code to run for it. Constructors accept plain
closures and convert them with [`wrap_callback`](@ref), so user code never names this type.

How it works: `f` is kept, with a pointer to a `@cfunction` compiled for `f`'s own type when the
`Callback` is built (`callback_pointer`). A call goes through that pointer with fixed argument types.
An `R` of `Nothing` discards what `f` returns, so a closure that ends in an assignment
(`v -> state[] = v`) is a valid `Callback{Nothing,…}`; any other `R` is converted to.

Argument types are concrete types or small unions of them (`Callback{Nothing,Tuple{Union{Int,Nothing}}}`):
a union crosses boxed (`UnionArgument`), and `f` is called with a value of the union, a static call per
member. `Any` works under Julia but does not trim: no `@cfunction` taking `Any` can be compiled ahead
of time, and a call of `f` with an `Any` is a run-time dispatch.

A `Callback` built while a package image or a JuliaC image is generated, and kept in a global,
comes back with a null pointer (images zero `Ptr` fields), and calling it throws. Build callbacks
when the program runs: in the UI function, or in an `__init__`.

The common shapes have names:

- `VoidCallback`: `() -> nothing`
- `StateCallback{S}`: `(new_state::S) -> nothing` — used with each component's state type, e.g.
  `StateCallback{InteractionState}`, `StateCallback{EditorState}`.
- `BoolCallback`, `IntCallback`: `(value) -> nothing`.

Other shapes are declared at the field, e.g. `Callback{Nothing,Tuple{String,Int}}`.
"""
struct Callback{R,Args<:Tuple}
    pointer::Ptr{Cvoid}  # A `@cfunction` of `CallAs{R}()`, compiled for `typeof(callable)`
    callable::Any

    function Callback{R,Args}(f::F) where {R,Args<:Tuple,F}
        return new{R,Args}(callback_pointer(R, Args, F), f)
    end
    Callback{R,Args}(callback::Callback{R,Args}) where {R,Args<:Tuple} = callback
end

const VoidCallback = Callback{Nothing,Tuple{}}
const StateCallback{S} = Callback{Nothing,Tuple{S}}
const BoolCallback = Callback{Nothing,Tuple{Bool}}
const IntCallback = Callback{Nothing,Tuple{Int}}

# `f::F`: an argument a method only passes on is compiled for `Function` rather than its own
# type, and building the `Callback` would then be a run-time dispatch.
"""
    wrap_callback(::Type{<:Callback}, f)

`f` as a callback of that type: a constructor's way to accept a plain closure. A callback that
already is of that type is passed through untouched.
"""
wrap_callback(::Type{Callback{R,Args}}, f::F) where {R,Args<:Tuple,F} = Callback{R,Args}(f)

# A field typed `Callback{…}` accepts a closure through a struct's default constructor too.
Base.convert(::Type{Callback{R,Args}}, f::F) where {R,Args<:Tuple,F} = Callback{R,Args}(f)
Base.convert(::Type{Callback{R,Args}}, callback::Callback{R,Args}) where {R,Args<:Tuple} = callback

"""
    CallAs{R}()

What a `Callback`'s pointer points at: called with the callable and the arguments, it calls one with
the other and returns an `R` — nothing at all for `Nothing`. A method per number of arguments rather
than one taking `args...`: a `@cfunction` of a varargs method is compiled for the varargs
signature, and the call inside it then has a tuple of unknown length to splat.
"""
struct CallAs{R} end

"""
    UnionArgument{U}(value)

An argument of a `Union` type `U`, as it crosses the `@cfunction` boundary: a concrete type, where
the union itself cannot be written in a `@cfunction` and `Any` has no specialization compiled ahead
of time — the compiler makes none for an abstract argument, so `juliac --trim` finds the pointer's
target missing ("unresolved cfunction"). The target unboxes it (`unboxed`) and calls the callable
with a `U`, which is split into a static call per member.
"""
struct UnionArgument{U}
    value::U
end

unboxed(argument) = argument
unboxed(argument::UnionArgument) = argument.value

for arity in 0:12
    arguments = [Symbol(:argument, i) for i in 1:arity]
    unboxed_arguments = [:(unboxed($argument)) for argument in arguments]
    @eval (::CallAs{R})(callable, $(arguments...)) where {R} = convert(R, callable($(unboxed_arguments...)))::R
    @eval (::CallAs{Nothing})(callable, $(arguments...)) = (callable($(unboxed_arguments...)); nothing)
end

# How a type crosses the `@cfunction` boundary. A bits type (that is not a singleton) is passed by
# value. A union is boxed (`UnionArgument`). Anything else is passed as the Julia object: `Any` on the
# calling side, `Ref{T}` on the receiving one — a reference to the object, so a mutable argument is
# the caller's, not a copy.
passed_by_value(T) = isbitstype(T) && !Base.issingletontype(T)
crossing_type(T) = T isa Union ? UnionArgument{T} : T
receiving_type(T) = T === Any ? Any : passed_by_value(T) ? T : Ref{crossing_type(T)}
calling_type(T) = passed_by_value(T) ? T : Any
crossing_argument(T, argument) = T isa Union ? :(UnionArgument{$T}(convert($T, $argument))) : :(convert($T, $argument))
returned_type(R) = R === Nothing ? Cvoid : passed_by_value(R) ? R : Any

"""
    callback_pointer(R, Args, F)

The `@cfunction` of `CallAs{R}()` for a callable of type `F` and arguments `Args`. Generated,
because `@cfunction` takes its types written out, and these come from `Args`.
"""
@generated function callback_pointer(::Type{R}, ::Type{Args}, ::Type{F}) where {R,Args,F}
    argument_types = Expr(:tuple, Ref{F}, map(receiving_type, Args.parameters)...)
    return quote
        $(Expr(:meta, :noinline))
        @cfunction($(CallAs{R}()), $(returned_type(R)), $argument_types)
    end
end

@noinline function null_callback_pointer()
    error("A callback built while a precompile or JuliaC image was generated was kept in a global, " *
        "and the image emptied its pointer. Build callbacks when the program runs, in the UI " *
        "function or an `__init__`.")
end

@generated function (callback::Callback{R,Args})(arguments::Vararg{Any,N}) where {R,Args,N}
    types = Args.parameters
    N == length(types) || return :(throw(MethodError(callback, arguments)))
    converted = [crossing_argument(types[i], :(arguments[$i])) for i in 1:N]
    call = :(ccall(pointer, $(returned_type(R)), (Any, $(map(calling_type, types)...)),
        callback.callable, $(converted...)))
    return quote
        $(Expr(:meta, :inline))
        pointer = callback.pointer
        pointer == C_NULL && null_callback_pointer()
        $(R === Nothing ? :($call; return nothing) : :(return $call::$R))
    end
end

# Building a callback can happen inside the code a callback points at — a click handler that
# wraps another closure. To inference that is a recursion through `callback_pointer`, and past a
# depth it stops following it: a trimmed program then lacks the code. The recursion is bounded, so
# it is told not to limit it.
let dont_limit = (arguments...) -> true
    for f in (callback_pointer, wrap_callback, VoidCallback, CallAs{Nothing}(), CallAs{Any}())
        for method in methods(f)
            method.recursion_relation = dont_limit
        end
    end
end
