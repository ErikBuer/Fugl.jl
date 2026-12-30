"""
The log, oldest first, capped at `APP_LOG_MAX_ENTRIES`.
"""
const APP_LOG = AppLogEntry[]
const APP_LOG_LOCK = ReentrantLock()
const APP_LOG_MAX_ENTRIES = 2000

"""
Bumped on every entry, so a view can tell whether the log changed without comparing it — the log
modal rebuilds its text only when this has moved.
"""
const app_log_generation = Ref(0)

"""
Warnings and errors logged since the log modal was last opened — what the status bar's Log button counts.
"""
const app_log_unseen_problems = Ref(0)

"""
The session's log file, open for appending while the app runs, and where it is (`install_app_log!`).
"""
const APP_LOG_FILE = Ref{Union{Nothing,IOStream}}(nothing)
const APP_LOG_FILE_PATH = Ref("")

"""
Where the session's log is written, as `install_app_log!` was told; empty before it.
"""
app_log_file_path()::String = APP_LOG_FILE_PATH[]

"""
    app_log!(level, source, message)

Add an entry to the log and its file. Safe from any thread.
"""
function app_log!(level::Logging.LogLevel, source::AbstractString, message::AbstractString)::Nothing
    return app_log!(AppLogEntry(now(), level, String(source), String(rstrip(message))))
end

function app_log!(entry::AppLogEntry)::Nothing
    level = entry.level
    lock(APP_LOG_LOCK) do
        push!(APP_LOG, entry)
        length(APP_LOG) > APP_LOG_MAX_ENTRIES && deleteat!(APP_LOG, 1:(length(APP_LOG)-APP_LOG_MAX_ENTRIES))
        app_log_generation[] += 1
        level >= Logging.Warn && (app_log_unseen_problems[] += 1)
        file = APP_LOG_FILE[]
        if file !== nothing
            try
                println(file, app_log_entry_text(entry))
                flush(file)
            catch
                # A full disk must not take logging — or the app — down with it.
            end
        end
    end
    # The status bar counts what is new, and an entry may arrive from any thread.
    Fugl.request_redraw!()
    return nothing
end

"""
The whole log as text, oldest first.
"""
app_log_text()::String = lock(() -> join((app_log_entry_text(e) for e in APP_LOG), "\n"), APP_LOG_LOCK)

"""Empty the log (the file keeps what was written)."""
function clear_app_log!()::Nothing
    lock(APP_LOG_LOCK) do
        empty!(APP_LOG)
        app_log_generation[] += 1
        app_log_unseen_problems[] = 0
    end
    return nothing
end

# ── What the app logs ─────────────────────────────────────────────────────────
#
# The app's own records are these calls, never the logging macros (see `AppLog.jl`). Each entry is also
# written to the process's stderr, as the console logger did, so a terminal session and `buer run` still
# say it.

"""
    log_info(message), log_warning(message), log_error(message)
    log_warning(message, exception), log_error(message, exception)
    log_warning(message, exception, backtrace), log_error(message, exception, backtrace)

Put `message` in the app's log at its level — followed, when given, by what `exception` says
(`exception_text`) and the first frames of its `backtrace` (`catch_backtrace()`).
"""
log_info(message::AbstractString)::Nothing = app_log_echoed!(Logging.Info, message)
log_warning(message::AbstractString)::Nothing = app_log_echoed!(Logging.Warn, message)
log_error(message::AbstractString)::Nothing = app_log_echoed!(Logging.Error, message)

log_warning(message::AbstractString, @nospecialize(exception))::Nothing =
    app_log_echoed!(Logging.Warn, exception_with_backtrace_text(message, exception, nothing))
log_error(message::AbstractString, @nospecialize(exception))::Nothing =
    app_log_echoed!(Logging.Error, exception_with_backtrace_text(message, exception, nothing))

log_warning(message::AbstractString, @nospecialize(exception), backtrace::Vector)::Nothing =
    app_log_echoed!(Logging.Warn, exception_with_backtrace_text(message, exception, backtrace))
log_error(message::AbstractString, @nospecialize(exception), backtrace::Vector)::Nothing =
    app_log_echoed!(Logging.Error, exception_with_backtrace_text(message, exception, backtrace))

"""An entry of the app's own, put in the log and written to stderr."""
function app_log_echoed!(level::Logging.LogLevel, message::AbstractString)::Nothing
    entry = AppLogEntry(now(), level, "app", String(rstrip(message)))
    app_log!(entry)
    # `Core.stderr`, not Base's `stderr`: a trimmed binary does not open Base's.
    println(Core.stderr, app_log_entry_text(entry))
    return nothing
end

"""
    problems_logged_while(f) -> (value, messages)

`f()`, and the messages of the warnings and errors the log took while it ran, oldest first: what a test
asks of a call that should, or should not, warn.
"""
function problems_logged_while(f)
    first_generation = lock(() -> app_log_generation[], APP_LOG_LOCK)
    value = f()
    messages = String[]
    lock(APP_LOG_LOCK) do
        added = min(app_log_generation[] - first_generation, length(APP_LOG))
        for entry in APP_LOG[(end-added+1):end]
            entry.level >= Logging.Warn && push!(messages, entry.message)
        end
    end
    return value, messages
end
