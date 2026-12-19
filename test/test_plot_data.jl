using Test
using Fugl
using Random

# The per-frame passes over plot data: their fast forms must agree with the plain loops, and the
# hashes that key the caches must see every point.

reference_extrema(values) = Fugl.finite_extrema_exact(values)
function reference_sorted(values)
    previous = -Inf32
    for value in values
        isnan(value) && continue
        value < previous && return false
        previous = value
    end
    return true
end

@testset "Plot data" begin
    @testset "fast passes agree with the plain loops" begin
        rng = MersenneTwister(1)
        specials = Float32[NaN32, Inf32, -Inf32, -0.0f0, 0.0f0]
        for _ in 1:5000
            n = rand(rng, [0, 1, 2, 3, 15, 16, 17, 33, 1001])
            values = randn(rng, Float32, n)
            rand(rng) < 0.5 && sort!(values)
            for _ in 1:rand(rng, 0:3)
                n > 0 && (values[rand(rng, 1:n)] = rand(rng, specials))
            end
            @test isequal(Fugl.finite_extrema(values), reference_extrema(values))
            @test Fugl.x_is_non_decreasing(values) == reference_sorted(values)
        end
        # A NaN between two values does not make them neighbours that can be skipped.
        @test !Fugl.x_is_non_decreasing(Float32[1, NaN32, 0])
        @test Fugl.x_is_non_decreasing(Float32[0, NaN32, 1])
        @test isequal(Fugl.finite_extrema(Float32[NaN32, Inf32]), (NaN32, NaN32))
    end

    @testset "the data hash sees every point" begin
        x = randn(MersenneTwister(2), Float32, 1001)
        y = randn(MersenneTwister(3), Float32, 1001)
        seen = Set{UInt}([Fugl.polyline_data_hash(x, y)])
        for i in eachindex(x)
            changed = copy(y)
            changed[i] = nextfloat(changed[i])
            push!(seen, Fugl.polyline_data_hash(x, changed))
        end
        @test length(seen) == length(x) + 1
        @test Fugl.polyline_data_hash(x, y) == Fugl.polyline_data_hash(copy(x), copy(y))
        @test Fugl.polyline_data_hash(x, y) != Fugl.polyline_data_hash(y, x)
        zero_signs = zeros(Float32, 8)
        negative_zero = copy(zero_signs)
        negative_zero[5] = -0.0f0
        @test Fugl.polyline_data_hash(zero_signs, zero_signs) != Fugl.polyline_data_hash(negative_zero, zero_signs)
    end

    @testset "elements share Float32 data, and the cache key follows it" begin
        y = zeros(Float32, 100)
        x = collect(Float32, 1:100)
        element = LinePlotElement(y; x_data=x)
        @test element.y_data === y && element.x_data === x
        @test LinePlotElement(Float64.(y)).y_data isa Vector{Float32}

        # Edited in place, the same arrays: the render cache's key must change all the same.
        before = Fugl.plot_elements_hash([LinePlotElement(y; x_data=x)])
        y[50] = 1.0f0
        @test Fugl.plot_elements_hash([LinePlotElement(y; x_data=x)]) != before
        @test Fugl.plot_elements_hash([LinePlotElement(y; x_data=x)]) ==
              Fugl.plot_elements_hash([LinePlotElement(copy(y); x_data=copy(x))])
    end
end
