using Test
using Logging
using Fugl
using Fugl.AppLog: AppLogger, APP_LOG, clear_app_log!, app_log_unseen_problems,
    log_info, log_error, problems_logged_while, exception_text

"""An exception of a type the log does not know, holding a message."""
struct AppLogTestError <: Exception
    message::String
end

@testset "The log" begin
    @testset "a record lands in the log, with its exception, and still reaches the console" begin
        clear_app_log!()
        console = IOBuffer()
        with_logger(AppLogger(ConsoleLogger(console))) do
            @info "Started"
            try
                error("the compiler is missing")
            catch exception
                @error "C build failed" exception = (exception, catch_backtrace())
            end
        end
        @test length(APP_LOG) == 2
        @test APP_LOG[2].level == Logging.Error && occursin("the compiler is missing", APP_LOG[2].message)
        @test app_log_unseen_problems[] == 1
        @test occursin("C build failed", String(take!(console)))
    end

    @testset "the log calls, an exception said by what it holds" begin
        clear_app_log!()
        _, problems = problems_logged_while() do
            log_info("Started")
            try
                error("the compiler is missing")
            catch exception
                log_error("C build failed", exception, catch_backtrace())
            end
        end
        @test length(APP_LOG) == 2 && APP_LOG[1].level == Logging.Info
        @test APP_LOG[2].level == Logging.Error && occursin("the compiler is missing", APP_LOG[2].message)
        @test only(problems) == APP_LOG[2].message
        @test app_log_unseen_problems[] == 1
        # A type the log does not know is said by its name and its message.
        @test exception_text(AppLogTestError("no vertices")) == "AppLogTestError: no vertices"
    end

    @testset "Fugl's own warnings are in the log" begin
        _, problems = problems_logged_while(() -> Fugl.pop_content_scale!())
        @test problems == ["Attempting to pop from empty content scale stack"]
    end
end
