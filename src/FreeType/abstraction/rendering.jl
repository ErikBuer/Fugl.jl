
function load_glyph(face::FTFont, glyph)
    gi = glyph_index(face, glyph)
    err = @lock face.lock FT_Load_Glyph(face, gi, FT_LOAD_RENDER)
    err == 0 || check_error(err, "Could not load glyph $(repr(glyph)) from $(face) to render.")
end

function loadglyph(face::FTFont, glyph, pixelsize::Integer)
    set_pixelsize(face, pixelsize)
    load_glyph(face, glyph)
    gl = @lock face.lock unsafe_load(face.glyph)
    @assert gl.format == FreeType.FT_GLYPH_FORMAT_BITMAP
    return gl
end

function renderface(face::FTFont, glyph, pixelsize::Integer)
    set_pixelsize(face, pixelsize)
    load_glyph(face, glyph)
    @lock getfield(face, :lock) begin
        slot = face_glyph_slot(face)
        @assert record_field(slot, Val(:format)) == FreeType.FT_GLYPH_FORMAT_BITMAP
        bitmap = record_field(slot, Val(:bitmap))
        metrics = record_field(slot, Val(:metrics))
        return glyphbitmap(bitmap), FontExtent(metrics)
    end
end

function extents(face::FTFont, glyph, pixelsize::Integer)
    set_pixelsize(face, pixelsize)
    load_glyph(face, glyph)
    return FontExtent(glyph_field(face, Val(:metrics)))
end

function glyphbitmap(bitmap::FreeType.FT_Bitmap)
    @assert bitmap.pixel_mode == FreeType.FT_PIXEL_MODE_GRAY
    width = Int(bitmap.width)
    rows = Int(bitmap.rows)
    bmp = Matrix{UInt8}(undef, width, rows)
    row = bitmap.buffer
    if bitmap.pitch < 0
        # Negative pitch means the rows are stored bottom-up: start at the last one and walk back.
        row -= bitmap.pitch * (rows - 1)
    end
    # `bmp` is column-major and each glyph row becomes a column, so row `r` lands contiguously at
    # offset (r-1)*width. Copying straight into it avoids wrapping every row in a temporary Array.
    GC.@preserve bmp begin
        for r in 1:rows
            unsafe_copyto!(pointer(bmp, (r - 1) * width + 1), row, width)
            row += bitmap.pitch
        end
    end
    return bmp
end
