# Holds what the trimmed `zoo_app` rendered against what the same file rendered under Julia. Exits
# non-zero, naming the file, where they disagree. See `zoo_app.jl`.
#
#   julia --project=test/trim test/trim/compare_zoo.jl <trimmed output> <julia output>
#
# The zoo has two spinners, whose glyph is read from the clock, so the two runs differ there and only
# there: the SVG is compared with the spinner's glyphs made one, the PNG may differ in a few hundred
# pixels (the two glyphs' squares), and the PDF, whose embedded font subset holds whichever glyph was
# drawn, must be complete and about as long. The file view has no clock in it and is compared byte for
# byte, but for its PNG: a globe's tiles are read in the background, so whether they have landed when
# the one frame is drawn is a race. It must be a picture of the right size with something in it.
using Fugl
using Fugl: decode_image_file

"""`text` with every glyph of the Julia spinner (U+E850–U+E85B) made the first."""
unspun(text::String) = map(c -> '\ue850' <= c <= '\ue85b' ? '\ue850' : c, text)
const MAX_PNG_DIFFERENCE = 600   # pixels: two spinner glyphs, at most

failures = String[]
fail(message) = (push!(failures, message); println("FAIL  ", message))
pass(message) = println("ok    ", message)

trimmed, julia = ARGS[1], ARGS[2]
both(name) = (joinpath(trimmed, name), joinpath(julia, name))

for name in ("files.svg", "files.pdf", "files_a4.pdf", "problems_logged.txt", "document.xml", "document_string.xml")
    a, b = both(name)
    read(a) == read(b) ? pass("$name identical") : fail("$name differs")
end

"""
A log file's entries, each its first line without the time it starts with (`hh:mm:ss `): an
entry's further lines may list a backtrace, whose frames are not the same trimmed and under Julia.
"""
entries(path::String) = [line[10:end] for line in eachline(path) if length(line) > 9 && line[3] == ':']
a, b = entries.(both("session.log"))
!isempty(a) && a == b ? pass("session.log: $(length(a)) entries, identical but for the times") :
fail("session.log is empty or its entries differ")

a, b = both("zoo.svg")
unspun(read(a, String)) == unspun(read(b, String)) ?
pass("zoo.svg identical but for the spinners") : fail("zoo.svg differs beyond the spinners")

a, b = decode_image_file.(both("zoo.png"))
if a === nothing || b === nothing || size(a) != size(b)
    fail("zoo.png is not a picture of the size of Julia's")
else
    differing = count(a .!= b)
    differing <= MAX_PNG_DIFFERENCE ? pass("zoo.png: $differing pixels differ") :
    fail("zoo.png: $differing pixels differ, more than the spinners' $MAX_PNG_DIFFERENCE")
end

a, b = decode_image_file.(both("files.png"))
if a === nothing || b === nothing || size(a) != size(b)
    fail("files.png is not a picture of the size of Julia's")
else
    colours = length(unique(a))
    colours > 100 ? pass("files.png: $colours colours") : fail("files.png: only $colours colours — drawn?")
end

a, b = read.(both("zoo.pdf"))
complete = startswith(String(a[1:min(end, 8)]), "%PDF-") && occursin("%%EOF", String(a[max(1, end - 16):end]))
complete && abs(length(a) - length(b)) <= length(b) ÷ 100 ? pass("zoo.pdf complete, $(length(a)) bytes") :
fail("zoo.pdf incomplete or $(length(a)) bytes against Julia's $(length(b))")

isempty(failures) || exit(1)
