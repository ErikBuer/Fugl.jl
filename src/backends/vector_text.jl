"""
    glyph_layout(font, text, x_origin, size_points) -> (positions, width)

Where every character sits, and how wide the run is, accumulated from the same advances and
kerning the raster path uses.

Backends need this because a reader may lay the string out with a different face than Fugl
measured it with, and substituted metrics would shift text away from the geometry drawn around it.
What each backend *does* with it differs: PDF places every glyph itself, while SVG anchors the run
and pins its total width (see the note in `svg_text.jl` on why it cannot do the former).
"""
function glyph_layout(font::FontHandle, text::AbstractString, x_origin::Float32, size_points::Real)
    positions = Float32[]
    pixelsize = max(1, round(Int, size_points))
    pen = x_origin
    previous_character::Union{Char,Nothing} = nothing

    for character in text
        if previous_character !== nothing
            kerning_x, _ = font_kerning(previous_character, character, font)
            pen += Float32(kerning_x)
        end
        push!(positions, pen)
        _, extent = render_glyph(font, character, pixelsize)
        pen += Float32(extent.advance[1])
        previous_character = character
    end
    return (positions, pen - x_origin)
end

"""
    glyph_x_positions(font, text, x_origin, size_points)::Vector{Float32}

The absolute x of every character. See [`glyph_layout`](@ref), whose first result this is.
"""
glyph_x_positions(font::FontHandle, text::AbstractString, x_origin::Float32, size_points::Real) =
    first(glyph_layout(font, text, x_origin, size_points))
