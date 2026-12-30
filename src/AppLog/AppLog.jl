# An application's log: its own entries (`log_info`, `log_warning`, `log_error`), the records of the logging
# macros (`AppLogger`), and a child process's stderr (`app_log_follow!`), kept in memory for a view to show, written
# to a file and echoed to the process's stderr. Fugl's own warnings are written here too. Moved from Buer as it
# was, so it names nothing of an application's — what is the app's (where the file goes, what the app's own
# exception types say) is handed in or answered by the app. Buer imports it from Fugl.
#
# Written for `juliac --trim`: an entry is written by these calls, never through the logging macros, whose
# record reaches the global logger — a value of no known type — through `invokelatest`, and a trimmed binary
# logged nothing. What an exception says is a branch per type (`exception_text`), not `showerror`.
module AppLog

using Logging
using Dates
# The one thing of Fugl's it uses: a log entry from another thread wakes the window (`Fugl.request_redraw!`,
# defined after this module is included; it is looked up when an entry is logged).
import ..Fugl

export AppLogEntry, AppLogger, APP_LOG, APP_LOG_LOCK, app_log_generation, app_log_unseen_problems
export app_log!, app_log_entry_text, app_log_text, clear_app_log!, install_app_log!, app_log_file_path
export log_info, log_warning, log_error, problems_logged_while, app_log_follow!

include("app_log_entry.jl")
include("exception_text.jl")
include("app_log.jl")
include("app_logger.jl")
include("child_process_log.jl")

end
