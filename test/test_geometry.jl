using Test
using Fugl: Geometry
using .Geometry: Vec2, Vec3, Vec4, Point2, Point3, Mat3, Mat4, Vec2f, Vec3f, Vec4f, Point2f, Point3f,
    Mat3f, Mat4f, NgonFace, Rectangle, dot, norm, normalize, cross

@testset "Geometry types" begin
    @testset "layout as OpenGL reads it" begin
        for (T, bytes) in ((Vec2f, 8), (Vec3f, 12), (Vec4f, 16), (Point2f, 8), (Point3f, 12),
                           (Mat3f, 36), (Mat4f, 64), (NgonFace{3,UInt32}, 12), (Rectangle, 16))
            @test isconcretetype(T)
            @test isbitstype(T)
            @test sizeof(T) == bytes
        end
        # A vector of them is packed: the floats in order, no padding.
        points = [Point2f(1, 2), Point2f(3, 4)]
        @test reinterpret(Float32, points) == Float32[1, 2, 3, 4]
        m = Mat4f(1:16...)
        @test reinterpret(Float32, [m]) == Float32.(1:16)
        @test reinterpret(UInt32, [NgonFace{3,UInt32}(0, 1, 2)]) == UInt32[0, 1, 2]
    end

    @testset "vectors and points" begin
        v = Vec4{Float32}(0, 0.5, 1, 1)
        @test v isa Vec4f
        @test (v.x, v.y, v.z, v.w) == (0.0f0, 0.5f0, 1.0f0, 1.0f0)
        @test v[2] == 0.5f0 && length(v) == 4 && size(v) == (4,)
        @test collect(v) == Float32[0, 0.5, 1, 1]
        @test Tuple(v) == (0.0f0, 0.5f0, 1.0f0, 1.0f0)
        @test_throws BoundsError v[5]
        @test Vec2(1, 2.5) isa Vec2{Float64}
        @test Vec2f(3) == Vec2f(3, 3)
        @test Point2f((1, 2)) == Point2f(1, 2)
        @test Vec3f(Point3f(1, 2, 3)) isa Vec3f
        @test Point3f([1.0, 2.0, 3.0]...) == Point3f(1, 2, 3)
        @test Point3(Float32[1, 2, 3]) isa Point3f
        @test_throws DimensionMismatch Vec3f([1, 2])
        @test convert(Point2f, (1, 2)) === Point2f(1, 2)
        @test Point2f[(1, 2), (3, 4)][2] === Point2f(3, 4)
        @test Vec2{Int}(1, 2) == [1, 2]
        @test hash(Vec2f(1, 2)) == hash(Vec2f(1, 2))
    end

    @testset "matrices" begin
        m = Mat4{Float32}(1:16...)  # column by column
        @test m[1, 1] == 1 && m[2, 1] == 2 && m[1, 2] == 5 && m[4, 4] == 16
        @test m.c2 === Vec4f(5, 6, 7, 8)
        @test m == reshape(Float32.(1:16), 4, 4)
        @test Mat4f(reshape(1:16, 4, 4)) === m
        @test Mat4(1.0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) isa Mat4{Float64}
        @test Mat3f(1, 0, 0, 0, 1, 0, 0, 0, 1) == [1 0 0; 0 1 0; 0 0 1]
        @test Mat3f([1 2 3; 4 5 6; 7 8 9])[1, 3] == 3
        @test_throws DimensionMismatch Mat3f(zeros(4, 4))
    end

    @testset "faces and rectangles" begin
        f = NgonFace{3,UInt32}(0, 1, 2)
        @test f == NgonFace{3,UInt32}((0x0, 0x1, 0x2))
        @test f[3] === UInt32(2) && length(f) == 3
        @test NgonFace{3,UInt32}[(0, 1, 2), (2, 3, 0)][2] == NgonFace{3,UInt32}(2, 3, 0)

        r = Rectangle(1, 2, 3, 4)
        @test r.width === 3.0f0
        @test Geometry.min_corner(r) == (1, 2) && Geometry.max_corner(r) == (4, 6)
        @test Geometry.center(r) == (2.5, 4)
    end

    @testset "arithmetic keeps the kind" begin
        a, b = Point2f(1, 2), Point2f(4, 6)
        @test b - a === Point2f(3, 4)
        @test a + Vec2f(1, 1) === Point2f(2, 3)
        @test Vec2f(1, 1) + a === Vec2f(2, 3)
        @test -a === Point2f(-1, -2)
        @test 2a === Point2f(2, 4) && a * 2 === Point2f(2, 4) && a / 2 === Point2f(0.5, 1)
        @test 2.0 * a isa Point2{Float64}
        @test map(abs, Vec3f(-1, 2, -3)) === Vec3f(1, 2, 3)
        @test zero(Vec4f) === Vec4f(0, 0, 0, 0) && zero(a) === Point2f(0, 0)
        @test copy(a) === a
        @test dot(Vec3f(1, 2, 3), Point3f(4, 5, 6)) === 32.0f0
        @test norm(b - a) === 5.0f0
        @test norm([3.0, 4.0]) == 5.0
        @test normalize(Vec2f(3, 4)) ≈ Vec2f(0.6, 0.8)
        @test cross(Vec3f(1, 0, 0), Vec3f(0, 1, 0)) === Vec3f(0, 0, 1)
        @test Point2f(1, 2) ≈ [1.0, 2.0 + 1e-9]
        @test !(Point2f(1, 2) ≈ Point2f(1, 2.1))
        @test isapprox(Point2f(1, 2), Point2f(1, 2.1); atol=0.2)
    end

    @testset "broadcasting keeps the kind" begin
        a = Point2f(1, -2)
        @test a .* 2 === Point2f(2, -4)
        @test abs.(a) === Point2f(1, 2)
        @test Float64.(a) === Point2{Float64}(1, -2)
        @test min.(a, Vec2f(0, 0)) === Point2f(0, -2)
        @test a .+ (1, 1) === Point2f(2, -1)
        @test (a .+ 1) .* 2 === Point2f(4, -2)
        m = Float32.(Mat4(1.0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1))
        @test m === one(Mat4f)
        @test Vec2f(1, 2) .* [1 2; 3 4] == [1 2; 6 8]  # another shape: an Array
        @test div.(Vec2{Int}(7, 9), 2) === Vec2{Int}(3, 4)
    end

    @testset "matrix products" begin
        m = Mat4f(1:16...)
        @test m * one(Mat4f) === m && one(Mat4f) * m === m
        @test m * Vec4f(1, 0, 0, 0) === m.c1
        @test m * Vec4f(1, 1, 1, 1) == vec(sum(reshape(Float32.(1:16), 4, 4); dims=2))
        @test transpose(m) == permutedims(reshape(Float32.(1:16), 4, 4))
        @test m' === transpose(m)
        @test all((m * m)[i, j] == sum(m[i, k] * m[k, j] for k in 1:4) for i in 1:4, j in 1:4)
        r = Mat3f(0, 1, 0, -1, 0, 0, 0, 0, 1)  # a quarter turn about z
        @test r * Point3f(1, 0, 0) === Point3f(0, 1, 0)
        @test r * Vec3f(0, 1, 0) === Vec3f(-1, 0, 0)
        @test r * transpose(r) === one(Mat3f)
        @test m + m === 2m && m - m === zero(Mat4f) && m / 2 === 0.5f0 * m
    end

    @test isempty(Test.detect_ambiguities(Geometry; recursive=true))
end
