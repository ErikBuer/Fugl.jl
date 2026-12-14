"""
    record_layout(::Type{T}) -> Type

The struct describing `T`'s memory layout.

The generated bindings hand out faces and glyph slots as pointers to *empty* placeholder types
(`__JL_FT_FaceRec_`), keeping the real field layout in a separate struct (`FT_FaceRec_`). Field
access has to be done against the latter.
"""
record_layout(::Type{T}) where {T} = T
record_layout(::Type{FreeType.__JL_FT_FaceRec_}) = FreeType.FT_FaceRec_
record_layout(::Type{FreeType.__JL_FT_GlyphSlotRec_}) = FreeType.FT_GlyphSlotRec_

"""
    record_field(pointer, Val(name))

Load field `name` from the C record `pointer` points at, without copying the rest of the record.
Returns the field's declared type.
"""
@inline function record_field(record_pointer::Ptr{T}, ::Val{name}) where {T,name}
    layout = record_layout(T)
    index = Base.fieldindex(layout, name)
    field_pointer = Ptr{fieldtype(layout, index)}(record_pointer + fieldoffset(layout, index))
    return unsafe_load(field_pointer)
end

"""
    face_field(font, Val(name))

Load one field of `font`'s face record. Takes the font's lock, like every other operation that
touches the native face.
"""
@inline function face_field(font::FTFont, name::Val)
    @lock getfield(font, :lock) record_field(getfield(font, :ft_ptr), name)
end

"""
    face_glyph_slot(font)::FT_GlyphSlot

Pointer to `font`'s glyph slot, holding whatever `FT_Load_Glyph` last put there. Caller must hold
the font's lock for as long as it reads through the result.
"""
@inline face_glyph_slot(font::FTFont) = record_field(getfield(font, :ft_ptr), Val(:glyph))

"""
    glyph_field(font, Val(name))

Load one field of the glyph slot currently loaded into `font`.
"""
@inline function glyph_field(font::FTFont, name::Val)
    @lock getfield(font, :lock) record_field(face_glyph_slot(font), name)
end
