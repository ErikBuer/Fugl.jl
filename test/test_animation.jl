using Test
using Fugl
using Fugl: begin_frame_time!, end_frame_time!, begin_redraw_requests!, interpolate, ease, NEXT_REDRAW_DEADLINE

@testset "Animation" begin
    begin_frame_time!(10.0)

    @testset "easings run from 0 to 1 without turning back" begin
        for easing in instances(Easing)
            covered = [ease(easing, t) for t in 0.0f0:0.05f0:1.0f0]
            @test covered[1] == 0 && covered[end] == 1
            @test issorted(covered)
        end
    end

    @testset "what can be interpolated" begin
        @test interpolate(2.0f0, 4.0f0, 0.5f0) === 3.0f0
        @test interpolate(2.0, 4.0, 0.5f0) === 3.0
        @test interpolate((0.0f0, 10.0f0), (10.0f0, 0.0f0), 0.5f0) === (5.0f0, 5.0f0)
        @test interpolate(Vec4f(0, 0, 0, 1), Vec4f(1, 0, 0, 1), 0.5f0) == Vec4f(0.5, 0, 0, 1)
    end

    @testset "a value over time" begin
        rest = Transition(1.0f0)
        @test !is_animating(rest) && transition_value(rest) == 1.0f0

        moving = Transition(0.0f0, 10.0f0; duration=1.0, easing=LinearEasing)
        @test transition_value(moving, 9.0) == 0.0f0  # Started after this frame's clock was read
        @test transition_value(moving, 10.0) == 0.0f0
        @test transition_value(moving, 10.5) ≈ 5.0f0
        @test transition_value(moving, 11.0) === 10.0f0
        @test !is_animating(moving, 11.0)

        @test transition_value(Transition(0.0f0, 1.0f0; duration=0)) == 1.0f0  # At once
        @test (@inferred transition_value(moving)) isa Float32
    end

    @testset "retargeting starts from where the value is" begin
        moving = Transition(0.0f0, 10.0f0; duration=1.0, easing=LinearEasing)
        begin_frame_time!(10.5)
        back = retarget(moving, 0.0f0; duration=1.0)
        @test transition_value(back) ≈ 5.0f0
        @test back.easing == LinearEasing
        @test retarget(back, 0.0f0; duration=1.0) === back  # Already going there
        @test retarget(Transition(0.0f0), 1.0f0; duration=1.0).easing == EaseOut
    end

    @testset "frames are asked for only while moving" begin
        moving = Transition(0.0f0, 1.0f0; duration=1.0)
        begin_redraw_requests!()
        animate!(moving)
        @test NEXT_REDRAW_DEADLINE[] < Inf
        begin_redraw_requests!()
        begin_frame_time!(20.0)
        @test animate!(moving) == 1.0f0
        @test NEXT_REDRAW_DEADLINE[] == Inf
    end

    end_frame_time!()
    @test abs(frame_time() - time()) < 1.0  # The wall clock between frames
end
