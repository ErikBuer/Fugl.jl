"""
A logger that puts every record in the app's log and hands it on to `forward` — the console logger
it was installed over — unchanged. What the logging macros write (a library's, Base's) reaches the log
this way, in a session that is not trimmed.
"""
struct AppLogger <: Logging.AbstractLogger
    forward::Logging.AbstractLogger
end

Logging.min_enabled_level(::AppLogger) = Logging.Info
Logging.shouldlog(::AppLogger, args...) = true
Logging.catch_exceptions(::AppLogger) = true

function Logging.handle_message(logger::AppLogger, level, message, _module, group, id, file, line; kwargs...)
    text = IOBuffer()
    print(text, message)
    for (key, value) in kwargs
        print(text, "\n  ", key, " = ", app_log_value_text(value))
    end
    app_log!(level, "app", String(take!(text)))

    forward = logger.forward
    if level >= Logging.min_enabled_level(forward) && Logging.shouldlog(forward, level, _module, group, id)
        Logging.handle_message(forward, level, message, _module, group, id, file, line; kwargs...)
    end
    return nothing
end

"""
A logged value as text. An exception reads as `showerror` would print it, with the first frames of
its backtrace when it carries one — enough to place it, without a page of the runtime's own frames.
"""
function app_log_value_text(value)::String
    if value isa Tuple{Exception,Any}
        exception, backtrace = value
        frames = stacktrace(backtrace)
        shown = join(("    " * sprint(show, frame) for frame in frames[1:min(end, 12)]), "\n")
        return sprint(showerror, exception) * (isempty(shown) ? "" : "\n" * shown)
    end
    value isa Exception && return sprint(showerror, value)
    text = value isa AbstractString ? String(value) : repr(value)
    return length(text) > 4000 ? first(text, 4000) * " …" : text
end

"""
    install_app_log!(path)

Start the session's log: open its file at `path` and put `AppLogger` in front of the current logger.
Called once, when the app starts.
"""
function install_app_log!(path::AbstractString)::Nothing
    global_logger() isa AppLogger && return nothing
    APP_LOG_FILE_PATH[] = String(path)
    try
        APP_LOG_FILE[] = open(path, "w")
    catch exception
        log_warning("Could not open the log file; the log is kept in the app only", exception)
    end
    global_logger(AppLogger(global_logger()))
    return nothing
end
