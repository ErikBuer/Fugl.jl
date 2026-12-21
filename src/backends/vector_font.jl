"""
    flate_compress(data)::Union{Vector{UInt8},Nothing}

`data` compressed by zlib (RFC 1950) — a PDF stream's `FlateDecode` and a WOFF table both — or
`nothing` when zlib refuses.
"""
function flate_compress(data::Vector{UInt8})::Union{Vector{UInt8},Nothing}
    isempty(data) && return UInt8[]
    bound = ccall((:compressBound, libz), Culong, (Culong,), length(data))
    output = Vector{UInt8}(undef, bound)
    output_length = Ref{Culong}(bound)
    status = ccall((:compress2, libz), Cint,
        (Ptr{UInt8}, Ptr{Culong}, Ptr{UInt8}, Culong, Cint),
        output, output_length, data, length(data), 6)
    status == 0 || return nothing
    return resize!(output, output_length[])
end

# --- the face ---------------------------------------------------------------------------------

"""
    font_file_bytes(font)::Union{Vector{UInt8},Nothing}

The raw TrueType file backing a face, or `nothing` when there is none to embed.

Faces are loaded by memory-mapping the file and handing FreeType the bytes, so the file is already
in hand and there is nothing to re-read from disk.
"""
function font_file_bytes(font::Abstraction.FTFont)::Union{Vector{UInt8},Nothing}
    mapped = getfield(font, :mmapped)
    mapped === nothing && return nothing
    return Vector{UInt8}(mapped)
end

font_file_bytes(::StubFont) = nothing

font_glyph_index(font::Abstraction.FTFont, character::Char)::Int =
    Int(Abstraction.glyph_index(font, character))

# Without a real face there are no glyph indices; everything maps to `.notdef` and the document
# still assembles, which is what keeps the export path runnable with FreeType disabled.
font_glyph_index(::StubFont, ::Char)::Int = 0

# --- reading and writing big-endian integers ----------------------------------------------------

read_u16(bytes::AbstractVector{UInt8}, offset::Integer)::UInt16 =
    (UInt16(bytes[offset+1]) << 8) | UInt16(bytes[offset+2])
read_u32(bytes::AbstractVector{UInt8}, offset::Integer)::UInt32 =
    (UInt32(bytes[offset+1]) << 24) | (UInt32(bytes[offset+2]) << 16) |
    (UInt32(bytes[offset+3]) << 8) | UInt32(bytes[offset+4])

write_u16!(io::IO, value::Integer) = write(io, hton(UInt16(value)))
write_u32!(io::IO, value::Integer) = write(io, hton(UInt32(value)))

function set_u16!(bytes::Vector{UInt8}, offset::Integer, value::Integer)
    bytes[offset+1] = UInt8((value >> 8) & 0xff)
    bytes[offset+2] = UInt8(value & 0xff)
    return bytes
end

function set_u32!(bytes::Vector{UInt8}, offset::Integer, value::Integer)
    for k in 0:3
        bytes[offset+1+k] = UInt8((value >> (8 * (3 - k))) & 0xff)
    end
    return bytes
end

"""Pad to a multiple of four bytes, as every table in an sfnt is."""
padded4(data::Vector{UInt8})::Vector{UInt8} = vcat(data, zeros(UInt8, mod(-length(data), 4)))

"""The sfnt table checksum: the sum of its big-endian 32-bit words, zero-padded."""
function table_checksum(data::Vector{UInt8})::UInt32
    padded = padded4(data)
    sum = UInt32(0)
    for offset in 0:4:length(padded)-1
        sum += read_u32(padded, offset)
    end
    return sum
end

# --- the subset ---------------------------------------------------------------------------------

"""
    truetype_tables(font_bytes)::Union{Dict{String,Vector{UInt8}},Nothing}

The tables of a TrueType file, by tag — or `nothing` for anything else (a collection, a CFF-flavoured
OpenType font), which is then embedded whole.
"""
function truetype_tables(font_bytes::Vector{UInt8})::Union{Dict{String,Vector{UInt8}},Nothing}
    length(font_bytes) < 12 && return nothing
    read_u32(font_bytes, 0) in (0x00010000, 0x74727565) || return nothing   # 1.0 or 'true'
    tables = Dict{String,Vector{UInt8}}()
    for index in 0:Int(read_u16(font_bytes, 4))-1
        record = 12 + 16 * index
        tag = String(font_bytes[record+1:record+4])
        offset = Int(read_u32(font_bytes, record + 8))
        len = Int(read_u32(font_bytes, record + 12))
        offset + len <= length(font_bytes) || return nothing
        tables[tag] = font_bytes[offset+1:offset+len]
    end
    all(haskey(tables, tag) for tag in ("head", "maxp", "loca", "glyf", "hhea", "hmtx")) || return nothing
    return tables
end

"""
    glyph_ranges(tables)::Vector{UnitRange{Int}}

Where each glyph's outline lies in `glyf` (zero-based byte ranges, empty for an empty glyph), read
from `loca` in whichever of its two formats `head` says.
"""
function glyph_ranges(tables::Dict{String,Vector{UInt8}})::Vector{UnitRange{Int}}
    glyph_count = Int(read_u16(tables["maxp"], 4))
    long_offsets = read_u16(tables["head"], 50) == 1
    loca = tables["loca"]
    offset_at(k) = long_offsets ? Int(read_u32(loca, 4k)) : 2 * Int(read_u16(loca, 2k))
    return [offset_at(g):offset_at(g + 1)-1 for g in 0:glyph_count-1]
end

"""
    glyph_closure(glyf, ranges, glyph_ids)::BitSet

The glyphs to keep: those asked for, `.notdef`, and every glyph a composite among them is built
from, followed down however deep the components go.
"""
function glyph_closure(glyf::Vector{UInt8}, ranges::Vector{UnitRange{Int}}, glyph_ids)::BitSet
    keep = BitSet()
    pending = Int[0]
    append!(pending, (g for g in glyph_ids if 0 <= g < length(ranges)))
    while !isempty(pending)
        glyph = pop!(pending)
        glyph in keep && continue
        push!(keep, glyph)
        range = ranges[glyph+1]
        length(range) >= 10 || continue
        # A negative contour count marks a composite: its components follow the 10-byte header.
        reinterpret(Int16, read_u16(glyf, first(range))) < 0 || continue
        offset = first(range) + 10
        while true
            flags = read_u16(glyf, offset)
            push!(pending, Int(read_u16(glyf, offset + 2)))
            offset += 4 + (flags & 0x0001 != 0 ? 4 : 2)    # ARG_1_AND_2_ARE_WORDS
            offset += flags & 0x0008 != 0 ? 2 :            # WE_HAVE_A_SCALE
                      flags & 0x0040 != 0 ? 4 :            # WE_HAVE_AN_X_AND_Y_SCALE
                      flags & 0x0080 != 0 ? 8 : 0          # WE_HAVE_A_TWO_BY_TWO
            flags & 0x0020 != 0 || break                   # MORE_COMPONENTS
        end
    end
    return keep
end

"""
    subset_truetype(font_bytes, glyph_ids; characters=nothing)::Vector{UInt8}

The font with every outline but those of `glyph_ids` (and what they are built from) emptied, every
glyph keeping its number. With `characters` — character → glyph index — the subset also gets a
character map of exactly those, and the tables a browser wants (`name`, `OS/2`, `post`); without,
only the tables a PDF reader reads from an embedded TrueType font.

A font this cannot subset (not TrueType, or malformed) is returned whole.
"""
function subset_truetype(font_bytes::Vector{UInt8}, glyph_ids;
    characters::Union{AbstractDict{Char,Int},Nothing}=nothing)::Vector{UInt8}

    tables = truetype_tables(font_bytes)
    tables === nothing && return font_bytes
    glyf = tables["glyf"]
    ranges = glyph_ranges(tables)
    keep = glyph_closure(glyf, ranges, glyph_ids)

    # The kept outlines, each padded to four bytes, and the offsets to them. Short offsets (half
    # the byte offset in 16 bits) whenever the new `glyf` is small enough, which a subset is.
    new_glyf = IOBuffer()
    offsets = Int[]
    for (glyph, range) in enumerate(ranges)
        push!(offsets, position(new_glyf))
        (glyph - 1) in keep && !isempty(range) && write(new_glyf, padded4(glyf[range .+ 1]))
    end
    push!(offsets, position(new_glyf))
    long_offsets = last(offsets) > 2 * 0xffff
    loca = IOBuffer()
    for offset in offsets
        long_offsets ? write_u32!(loca, offset) : write_u16!(loca, offset ÷ 2)
    end

    head = copy(tables["head"])
    set_u16!(head, 50, long_offsets ? 1 : 0)
    set_u32!(head, 8, 0)    # checkSumAdjustment, set once the file is assembled

    subset = Dict{String,Vector{UInt8}}(
        "head" => head, "hhea" => tables["hhea"], "hmtx" => tables["hmtx"], "maxp" => tables["maxp"],
        "glyf" => take!(new_glyf), "loca" => take!(loca))
    # The hinting programs: the outlines kept were drawn against them.
    for tag in ("cvt ", "fpgm", "prep")
        haskey(tables, tag) && (subset[tag] = tables[tag])
    end
    if characters !== nothing
        for tag in ("name", "OS/2", "gasp")
            haskey(tables, tag) && (subset[tag] = tables[tag])
        end
        subset["cmap"] = character_map_table(characters)
        subset["post"] = post_without_names(tables)
    end
    return sfnt_file(subset, read_u32(font_bytes, 0))
end

"""
    character_map_table(characters)::Vector{UInt8}

A `cmap` mapping exactly these characters: format 4 for the Basic Multilingual Plane (Windows,
Unicode BMP), and format 12 as well when a character lies beyond it.
"""
function character_map_table(characters::AbstractDict{Char,Int})::Vector{UInt8}
    mapped = sort!([(UInt32(c), g) for (c, g) in characters if g > 0 && UInt32(c) <= 0x10ffff])
    basic = [(c, g) for (c, g) in mapped if c < 0xffff]

    # Format 4: a segment per character, then the terminating 0xFFFF segment, each glyph reached by
    # its idDelta (glyph − code, modulo 65536).
    segments = vcat([(c, c, (g - Int(c)) & 0xffff) for (c, g) in basic], [(0xffff, 0xffff, 1)])
    count = length(segments)
    entry_selector = floor(Int, log2(count))
    search_range = 2 * 2^entry_selector
    format4 = IOBuffer()
    for value in (4, 16 + 8count, 0, 2count, search_range, entry_selector, 2count - search_range)
        write_u16!(format4, value)
    end
    foreach(s -> write_u16!(format4, s[2]), segments)    # endCode
    write_u16!(format4, 0)                               # reservedPad
    foreach(s -> write_u16!(format4, s[1]), segments)    # startCode
    foreach(s -> write_u16!(format4, s[3]), segments)    # idDelta
    foreach(_ -> write_u16!(format4, 0), segments)       # idRangeOffset
    subtables = [(UInt16(1), take!(format4))]

    if any(c >= 0xffff for (c, _) in mapped)
        format12 = IOBuffer()
        write_u16!(format12, 12); write_u16!(format12, 0)
        write_u32!(format12, 16 + 12length(mapped)); write_u32!(format12, 0)
        write_u32!(format12, length(mapped))
        for (c, g) in mapped
            write_u32!(format12, c); write_u32!(format12, c); write_u32!(format12, g)
        end
        push!(subtables, (UInt16(10), take!(format12)))
    end

    cmap = IOBuffer()
    write_u16!(cmap, 0); write_u16!(cmap, length(subtables))
    offset = 4 + 8length(subtables)
    for (encoding, data) in subtables
        write_u16!(cmap, 3); write_u16!(cmap, encoding); write_u32!(cmap, offset)
        offset += length(data)
    end
    foreach(s -> write(cmap, s[2]), subtables)
    return take!(cmap)
end

"""
The `post` table as version 3: the same metrics, no glyph names — which are half of what the
original table holds and nothing a renderer reads.
"""
function post_without_names(tables::Dict{String,Vector{UInt8}})::Vector{UInt8}
    post = haskey(tables, "post") && length(tables["post"]) >= 32 ? tables["post"][1:32] : zeros(UInt8, 32)
    return set_u32!(post, 0, 0x00030000)
end

"""
    sfnt_file(tables, version)::Vector{UInt8}

Assemble tables into a TrueType file: the directory sorted by tag, every table at a four-byte
boundary, and `head`'s checkSumAdjustment making the whole file sum to 0xB1B0AFBA.
"""
function sfnt_file(tables::Dict{String,Vector{UInt8}}, version::UInt32)::Vector{UInt8}
    tags = sort!(collect(keys(tables)))
    count = length(tags)
    entry_selector = floor(Int, log2(count))
    search_range = 16 * 2^entry_selector

    io = IOBuffer()
    write_u32!(io, version)
    for value in (count, search_range, entry_selector, 16count - search_range)
        write_u16!(io, value)
    end
    offset = 12 + 16count
    for tag in tags
        write(io, codeunits(tag))
        write_u32!(io, table_checksum(tables[tag]))
        write_u32!(io, offset)
        write_u32!(io, length(tables[tag]))
        offset += length(padded4(tables[tag]))
    end
    foreach(tag -> write(io, padded4(tables[tag])), tags)
    file = take!(io)

    head_offset = Int(read_u32(file, 12 + 16 * (findfirst(==("head"), tags) - 1) + 8))
    set_u32!(file, head_offset + 8, 0xb1b0afba - table_checksum(file))
    return file
end

"""
    woff_file(sfnt)::Vector{UInt8}

A TrueType file as WOFF 1.0: the same tables, each zlib-compressed where that makes it smaller.
What an SVG embeds, because base64 does not compress and a subset's `loca` and `hmtx` are mostly
zeros.
"""
function woff_file(sfnt::Vector{UInt8})::Vector{UInt8}
    count = Int(read_u16(sfnt, 4))
    # Each table: its tag, checksum, length and the bytes stored for it.
    entries = Tuple{Vector{UInt8},UInt32,Int,Vector{UInt8}}[]
    for index in 0:count-1
        record = 12 + 16 * index
        start = Int(read_u32(sfnt, record + 8))
        len = Int(read_u32(sfnt, record + 12))
        data = sfnt[start+1:start+len]
        compressed = flate_compress(data)
        stored = compressed !== nothing && length(compressed) < len ? compressed : data
        push!(entries, (sfnt[record+1:record+4], read_u32(sfnt, record + 4), len, stored))
    end

    total_sfnt_size = 12 + 16count + sum(entry -> entry[3] + mod(-entry[3], 4), entries; init=0)
    offset = 44 + 20count
    directory = IOBuffer()
    for (tag, checksum, original_length, stored) in entries
        write(directory, tag)
        write_u32!(directory, offset)
        write_u32!(directory, length(stored))
        write_u32!(directory, original_length)
        write_u32!(directory, checksum)
        offset += length(padded4(stored))
    end

    io = IOBuffer()
    write(io, codeunits("wOFF"))
    write_u32!(io, read_u32(sfnt, 0))
    write_u32!(io, offset)                 # the WOFF file's length
    write_u16!(io, count); write_u16!(io, 0)
    write_u32!(io, total_sfnt_size)
    write_u16!(io, 1); write_u16!(io, 0)   # version of the font data, 1.0
    for _ in 1:5
        write_u32!(io, 0)                  # no metadata, no private data
    end
    write(io, take!(directory))
    for entry in entries
        write(io, padded4(entry[4]))
    end
    return take!(io)
end
