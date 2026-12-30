# The log (`Fugl.AppLog`): an application's own records, the logging macros' records through
# `AppLogger`, and a child process's stderr. Fugl writes its own warnings here rather than through
# the macros, whose records a trimmed program drops.

using Test
using Logging
using Fugl
using Fugl.AppLog: AppLogger, APP_LOG, APP_LOG_LOCK, clear_app_log!, app_log_unseen_problems, app_log_follow!,
    log_info, log_error, problems_logged_while, exception_text

"""An exception of a type the log does not know, holding a message."""
struct AppLogTestError <: Exception
    message::String
end

"""Wait for the log to hold an entry satisfying `predicate`, for at most `timeout` seconds."""
function wait_for_entry(predicate; timeout=30.0)
    timedwait(() -> lock(() -> any(predicate, APP_LOG), APP_LOG_LOCK), timeout; pollint=0.05)
    return lock(() -> findfirst(predicate, APP_LOG), APP_LOG_LOCK)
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

    @testset "a child process's stderr is logged, a log block as one entry at its level" begin
        clear_app_log!()
        julia = joinpath(Sys.BINDIR, Base.julia_exename())
        script = """
        println(stderr, "plain output")
        @error "boom" detail = 42
        """
        errors = Pipe()
        process = run(pipeline(`$julia --startup-file=no -e $script`; stderr=errors); wait=false)
        close(errors.in)
        app_log_follow!(errors.out, "test process")
        wait(process)
        index = wait_for_entry(e -> occursin("boom", e.message))
        @test index !== nothing
        entry = APP_LOG[index]
        @test entry.level == Logging.Error && entry.source == "test process"
        @test occursin("detail = 42", entry.message)
        @test wait_for_entry(e -> e.message == "plain output") !== nothing
    end
end
