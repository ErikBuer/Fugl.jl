"""
`name` and the message a Base exception holds, as its `showerror` writes them: `ArgumentError: …`. A
message is an `AbstractString`; one not written out yet (a `LazyString`, whose parts are of any type) is
left out, and the exception reads as its name.
"""
function named_exception_text(name::String, message::AbstractString)::String
    message isa String && return string(name, ": ", message)
    message isa SubString{String} && return string(name, ": ", message)
    return name
end

"""
    exception_text(exception) -> String

What `exception` says, in a line: as `showerror` writes it for Base's types told apart here; for any other
type its name, and the text of its `message` (or `msg`) field when it has one that is a `String`
(`MeshReadError: no vertices`) — the one thing a type the log cannot know is asked, read with the
`isdefined`/`getfield` builtins, which a trimmed binary keeps. An app saying more of its own types does so
in a function of its own that falls back on this one (Buer's `exception_text`).
"""
function exception_text(@nospecialize(exception))::String
    if exception isa ErrorException
        message = exception.msg
        message isa String && return message
        message isa SubString{String} && return String(message)
        return "ErrorException"
    end
    exception isa ArgumentError && return named_exception_text("ArgumentError", exception.msg)
    exception isa DimensionMismatch && return named_exception_text("DimensionMismatch", exception.msg)
    exception isa AssertionError && return named_exception_text("AssertionError", exception.msg)
    exception isa OverflowError && return named_exception_text("OverflowError", exception.msg)
    exception isa Base.IOError && return named_exception_text("IOError", exception.msg)
    exception isa SystemError && return string("SystemError: ", exception.prefix, ": ", Libc.strerror(exception.errnum))
    exception isa EOFError && return "EOFError: read end of file"
    # A background task's failure, as `fetch` raises it: what the task threw.
    exception isa TaskFailedException && return exception_text(exception.task.exception)
    name = String(getfield(getfield(typeof(exception), :name)::Core.TypeName, :name)::Symbol)
    for field in (:message, :msg)
        isdefined(exception, field) || continue
        message = getfield(exception, field)
        message isa String && return named_exception_text(name, message)
    end
    return name
end

"""How many of a backtrace's frames an entry lists: enough to place the error."""
const APP_LOG_BACKTRACE_FRAMES = 12

"""
The message, what the exception says, and — given a backtrace — the first frames of where it was thrown.
Each frame is looked up by its pointer (`StackTraces.lookup`) rather than through `stacktrace`, which also
reads the interpreter's frames, of no known type; a trimmed binary has no interpreter.
"""
function exception_with_backtrace_text(message::AbstractString, @nospecialize(exception),
    backtrace::Union{Nothing,Vector})::String
    text = IOBuffer()
    print(text, message)
    print(text, "\n  ")
    print(text, exception_text(exception))
    backtrace === nothing && return String(take!(text))
    listed = 0
    for pointer in backtrace
        pointer isa Ptr{Cvoid} || continue
        for frame in Base.StackTraces.lookup(pointer)
            (frame.from_c || listed == APP_LOG_BACKTRACE_FRAMES) && continue
            listed += 1
            print(text, "\n    ")
            print(text, String(frame.func))
            print(text, " at ")
            print(text, String(frame.file))
            print(text, ':')
            print(text, frame.line)
        end
    end
    return String(take!(text))
end
