"""
Guardrail for storing callbacks as `Callback`s, not `::Function`s.

Struct fields must not be typed `Function` (or contain `Function` in a Union /
type parameter): a type-erased callback field severs the static call graph, so the
callback is JIT-compiled on first interaction instead of at tree construction, and
full AOT compilation (JuliaC --trim) cannot see through it. Store callbacks as
`VoidCallback` / `StateCallback{S}` / `Callback{...}` and coerce user input
with `wrap_callback` in the constructor (see src/callbacks.jl).

Higher-order function *arguments* are fine — this test only checks struct fields.
"""

using Test
using Fugl

# Deliberate exceptions, as "TypeName.fieldname" strings, with the reason documented here.
const FUNCTION_FIELD_ALLOWLIST = Set{String}([])

function type_contains_function(T)
    T === Function && return true
    T isa Union && return type_contains_function(T.a) || type_contains_function(T.b)
    T isa UnionAll && return type_contains_function(Base.unwrap_unionall(T))
    if T isa DataType
        for p in T.parameters
            type_contains_function(p) && return true
        end
    end
    return false
end

@testset "No type-erased ::Function struct fields" begin
    offenders = String[]
    for name in names(Fugl, all=true)
        t = try
            getfield(Fugl, name)
        catch
            continue
        end
        (t isa DataType && t.name.module === Fugl) || continue
        isabstracttype(t) && continue
        for (fname, ftype) in zip(fieldnames(t), fieldtypes(t))
            if type_contains_function(ftype)
                key = "$(t.name.name).$(fname)"
                key in FUNCTION_FIELD_ALLOWLIST || push!(offenders, "$key::$ftype")
            end
        end
    end
    if !isempty(offenders)
        @error "Type-erased Function fields found — use Callback types from src/callbacks.jl instead:" *
               "\n" * join(["  - $o" for o in offenders], "\n")
    end
    @test isempty(offenders)
end

include("runtime_dispatches.jl")

mutable struct CallbackTestBox
    value::Int
end

@testset "Callback" begin
    count = Ref(0)
    increment = wrap_callback(VoidCallback, () -> count[] += 1)  # Returns an Int, which is dropped
    increment()
    increment()
    @test count[] == 2
    @test wrap_callback(VoidCallback, increment) === increment

    # A return type is converted to; arguments are converted to the signature's types.
    add = Fugl.Callback{Float32,Tuple{Int,Float64}}((a, b) -> a + b)
    @test add(2, 0.5) === 2.5f0
    @test add(Int32(2), 1) === 3.0f0

    # `Any` passes whatever comes, `nothing` included.
    seen = Any[]
    record = Fugl.Callback{Nothing,Tuple{Any}}(x -> push!(seen, x))
    record(nothing)
    record(3)
    @test seen == Any[nothing, 3]

    # A mutable argument arrives as the caller's object, not a copy.
    box = CallbackTestBox(0)
    Fugl.Callback{Nothing,Tuple{CallbackTestBox}}(b -> b.value = 42)(box)
    @test box.value == 42

    # A union return comes back as either member.
    card = Fugl.Callback{Union{Nothing,AbstractView},Tuple{String}}(t -> isempty(t) ? nothing : Fugl.TextLabel(t))
    @test card("") === nothing
    @test card("x") isa AbstractView

    # A callback built inside another, as a click handler does.
    outer = wrap_callback(VoidCallback, () -> wrap_callback(VoidCallback, () -> count[] += 100)())
    outer()
    @test count[] == 102

    # A field typed `Callback` takes a closure through the default constructor.
    @test Fugl.ClickResult(1, () -> nothing).action isa VoidCallback

    # Calling one is static, whatever closure it holds: what `juliac --trim` needs.
    @test runtime_dispatches(c -> c(), (VoidCallback,)) == String[]
    @test runtime_dispatches((c, s) -> c(s), (StateCallback{Fugl.EditorState}, Fugl.EditorState)) == String[]
    @test runtime_dispatches((c, t) -> c(t), (Fugl.Callback{Union{Nothing,AbstractView},Tuple{String}}, String)) == String[]
end
