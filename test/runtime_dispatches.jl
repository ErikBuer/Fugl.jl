"""
    runtime_dispatches(f, argtypes)

Statements in `f`'s optimized IR that are dispatched at run time.

This is the machine-readable form of what `@code_warntype` shows a human: in optimized IR a
statically resolved call is an `:invoke`, so anything left as a `:call` to a generic function is
a dispatch the compiler could not resolve. Those are what make code slow *and* what `--trim`
rejects, so they are worth asserting on rather than eyeballing.
"""
function runtime_dispatches(f, argtypes)
    found = String[]
    for (code_info, _) in Base.code_typed(f, argtypes; optimize=true)
        for statement in code_info.code
            statement isa Expr && statement.head === :call || continue
            callee = statement.args[1]
            resolved = if callee isa GlobalRef && isdefined(callee.mod, callee.name)
                getfield(callee.mod, callee.name)
            elseif callee isa Function
                callee
            else
                nothing
            end
            # Intrinsics and builtins are emitted directly; they are not dispatches.
            resolved isa Core.IntrinsicFunction && continue
            resolved isa Core.Builtin && continue
            push!(found, string(statement))
        end
    end
    return found
end
