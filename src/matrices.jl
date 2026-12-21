"""
    get_orthographic_matrix(left::T, right::T, bottom::T, top::T, near::T, far::T)::Matrix{T} where {T<:Real}

Create an orthographic projection matrix.
"""
@inline function get_orthographic_matrix(left::T, right::T, bottom::T, top::T, near::T, far::T)::Mat4{Float32} where {T<:Real}
    # The scales in Float64, the offsets in `T`: as the matrix literal this replaces computed them
    # (it mixed the two, which made it a call `juliac --trim` cannot compile). Column by column.
    return Mat4{Float32}(
        2.0 / (right - left), 0, 0, 0,
        0, 2.0 / (top - bottom), 0, 0,
        0, 0, -2.0 / (far - near), 0,
        -(right + left) / (right - left), -(top + bottom) / (top - bottom), -(far + near) / (far - near), 1,
    )
end

function get_identity_matrix()
    return Float32.(Mat4(
        1.0, 0.0, 0.0, 0.0,
        0.0, 1.0, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        0.0, 0.0, 0.0, 1.0,
    ))
end
"""
    projection_with_affine(projection_matrix, transform::NTuple{6,Float32})::Mat4{Float32}

The projection for a subtree whose local coordinates are mapped into the parent's by `transform`
(see [`affine_compose`](@ref)): `projection_matrix * transform`, so a local point is first moved
by the affine and then projected as the parent would project it.

This is the GL backend's counterpart of a vector backend's `begin_group` — the same affine, put
in the matrix the vertex shaders apply instead of on a group. A full product, not a rescale of
the diagonal, so it composes with a parent that is itself rotated.
"""
function projection_with_affine(projection_matrix::Mat4{Float32}, transform::NTuple{6,Float32})::Mat4{Float32}
    a, b, c, d, e, f = transform
    local_to_parent = Mat4{Float32}(
        a, b, 0.0f0, 0.0f0,
        c, d, 0.0f0, 0.0f0,
        0.0f0, 0.0f0, 1.0f0, 0.0f0,
        e, f, 0.0f0, 1.0f0,
    )
    return projection_matrix * local_to_parent
end

"""
    with_affine_transform(f, projection_matrix, transform::NTuple{6,Float32})

Run `f(local_projection)` with everything it draws mapped into the parent's coordinates by
`transform`. The GL backend gets the affine composed into the projection
([`projection_with_affine`](@ref)); a vector backend, which reads the coordinates it is handed
and not the projection, gets it as a group (`begin_group`). Whatever `f` draws through
`local_projection` lands in the same place on both.

[`AFFINE_IDENTITY`](@ref) changes nothing and runs `f` on the projection as it is, so a caller
whose transform is often the identity (an unrotated label) need not test for it.
"""
function with_affine_transform(f::F, projection_matrix::Mat4{Float32}, transform::NTuple{6,Float32}) where {F}
    transform == AFFINE_IDENTITY && return f(projection_matrix)
    if vector_output(current_backend())
        begin_group(current_backend(), transform)
        try
            return f(projection_matrix)
        finally
            end_group(current_backend())
        end
    end
    return f(projection_with_affine(projection_matrix, transform))
end
