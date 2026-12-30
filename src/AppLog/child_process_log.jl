"""
Read a started process's stderr — `pipe`, the end of it this process reads — into the log under `source` until
the process closes it, echoing every line to the app's own stderr so a terminal session still sees it. Julia's
console log blocks — `┌ Error: …`, `│ …`, `└ @ file:line` — become one entry at their own level; any other line
is an entry of its own. The process is started by whoever calls this: the log does not start the app's
processes.
"""
function app_log_follow!(pipe::Base.PipeEndpoint, source::String)::Nothing
    Threads.@spawn begin
        block = String[]
        block_level = Logging.Info
        try
            for line in eachline(pipe)
                println(Core.stderr, line)
                if startswith(line, "┌ ")
                    isempty(block) || app_log!(block_level, source, join(block, "\n"))
                    block = [line[nextind(line, 0, 3):end]]
                    block_level = startswith(line, "┌ Error") ? Logging.Error :
                                  startswith(line, "┌ Warning") ? Logging.Warn : Logging.Info
                elseif !isempty(block) && (startswith(line, "│") || startswith(line, "└"))
                    push!(block, line)
                    if startswith(line, "└")
                        app_log!(block_level, source, join(block, "\n"))
                        empty!(block)
                    end
                else
                    isempty(block) || (app_log!(block_level, source, join(block, "\n")); empty!(block))
                    # A crash prints its signal and backtrace here; anything else is the code's output.
                    level = occursin(r"^\[\d+\] signal|^ERROR:|^LoadError|^Unhandled", line) ? Logging.Error : Logging.Info
                    isempty(strip(line)) || app_log!(level, source, line)
                end
            end
            isempty(block) || app_log!(block_level, source, join(block, "\n"))
        catch
            # The pipe closing under a killed process is the normal end, not something to report.
        end
    end
    return nothing
end
