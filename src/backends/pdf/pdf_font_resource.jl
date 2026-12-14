"""
An indirect object's number. Objects are numbered from 1 in the order they are added, and the
number is how everything else refers to them (`3 0 R`).

Defined here rather than with the document because `PDFFontResource` is a *field* of `PDFDocument`
and so has to exist first, while the functions below only mention the document at call time.
"""
const PDFObjectNumber = Int

"""
A font that has been embedded in a document, and the state needed to keep using it.

`glyph_ids` accumulates every character actually drawn, because the pieces that describe the font
— its widths array and its ToUnicode mapping — can only be written once that is known, at the end.
"""
mutable struct PDFFontResource
    name::String                       # resource name in the content stream, e.g. "F1"
    font_object::PDFObjectNumber       # the Type0 font, reserved up front and filled in at the end
    font::FontHandle
    units_per_em::Float32
    glyph_ids::Dict{Char,Int}          # character -> glyph index in the font
end

