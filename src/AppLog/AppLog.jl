module AppLog

using Logging
using Dates
# The one thing of Fugl's it uses: a log entry from another thread wakes the window (`Fugl.request_redraw!`,
# defined after this module is included; it is looked up when an entry is logged).
import ..Fugl

export AppLogEntry, AppLogger, APP_LOG, APP_LOG_LOCK, app_log_generation, app_log_unseen_problems
export app_log!, app_log_entry_text, app_log_text, clear_app_log!, install_app_log!, app_log_file_path
export log_info, log_warning, log_error, problems_logged_while

include("app_log_entry.jl")
include("exception_text.jl")
include("app_log.jl")
include("app_logger.jl")

end
