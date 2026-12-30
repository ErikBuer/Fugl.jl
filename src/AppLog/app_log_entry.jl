"""
One line, or one multi-line record, of the log.
"""
struct AppLogEntry
    time::DateTime
    level::Logging.LogLevel
    source::String   # "app", or the child process it came from
    message::String
end

"""
How an entry reads, in the modal and in the file: time, level, where from, and the message.
"""
function app_log_entry_text(entry::AppLogEntry)::String
    level = entry.level >= Logging.Error ? "ERROR" : entry.level >= Logging.Warn ? "WARN " :
                                                     entry.level >= Logging.Info ? "INFO " : "DEBUG"
    # Written a piece at a time: `Dates.format` reads its format string at run time, and a `string`, `join`
    # or `repeat` of several pieces is compiled for pieces of any type, neither of which trims.
    text = IOBuffer()
    for (index, part) in enumerate((Dates.hour(entry.time), Dates.minute(entry.time), Dates.second(entry.time)))
        index > 1 && print(text, ':')
        part < 10 && print(text, '0')
        print(text, part)
    end
    print(text, ' ')
    print(text, level)
    print(text, " [")
    print(text, entry.source)
    print(text, "] ")
    header_width = position(text)
    for (index, line) in enumerate(eachsplit(entry.message, '\n'))
        if index > 1
            print(text, '\n')
            for _ in 1:header_width
                print(text, ' ')
            end
        end
        print(text, line)
    end
    return String(take!(text))
end
