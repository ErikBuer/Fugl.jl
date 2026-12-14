"""
    colormap_image(normalized, colormap, nan_color, tex_x_min, tex_y_min, tex_x_max, tex_y_max)

Turn the normalized matrix `apply_colormap_to_matrix` produces into an RGBA image, cropped to the
requested texture sub-range.

# Which way round the matrix goes

The GL path uploads this matrix straight to `GL.Texture`, which passes `size(data)` to
`glTexImage2D` as `(width, height)`. A Julia matrix is `(rows, columns)`, so the **first**
dimension becomes the texture's *x* and the second its *y* — the transpose of how a matrix is
normally read as a picture, and the same `(w, h)` versus `(h, w)` trap that makes Fugl's `Image`
component unusable for externally sized boxes.

That is the orientation on screen, so it is the orientation here: `normalized[x, y]`. Writing this
the intuitive way round produced an export transposed against the canvas, which reads as a 90°
rotation.

`y` is emitted bottom-up: the quad's bottom-left corner takes `tex_y_min`, so the second index
grows *upward* on screen while image rows grow downward.

`-1` marks a NaN sample (the sentinel `apply_colormap_to_matrix` writes) and takes `nan_color`
rather than a colormap entry.
"""
function colormap_image(
    normalized::Matrix{Float32},
    colormap::Symbol,
    nan_color::Tuple{Float32,Float32,Float32,Float32},
    tex_x_min::Float32, tex_y_min::Float32,
    tex_x_max::Float32, tex_y_max::Float32
)::Union{Matrix{RGBA{N0f8}},Nothing}

    x_extent, y_extent = size(normalized)
    (x_extent == 0 || y_extent == 0) && return nothing

    # Texture coordinates are fractions of the whole matrix; convert to inclusive index ranges,
    # clamped so a degenerate or slightly-out-of-range crop still names at least one sample.
    to_range(low, high, count) = begin
        first_index = clamp(floor(Int, clamp(low, 0.0f0, 1.0f0) * count) + 1, 1, count)
        last_index = clamp(ceil(Int, clamp(high, 0.0f0, 1.0f0) * count), first_index, count)
        first_index:last_index
    end

    x_indices = to_range(tex_x_min, tex_x_max, x_extent)
    y_indices = to_range(tex_y_min, tex_y_max, y_extent)

    nan_rgba = RGBA{N0f8}(clamp(nan_color[1], 0, 1), clamp(nan_color[2], 0, 1),
        clamp(nan_color[3], 0, 1), clamp(nan_color[4], 0, 1))

    image = Matrix{RGBA{N0f8}}(undef, length(y_indices), length(x_indices))
    for (row, y) in enumerate(reverse(y_indices))
        for (column, x) in enumerate(x_indices)
            value = normalized[x, y]
            if value < 0.0f0 || isnan(value)
                image[row, column] = nan_rgba
            else
                red, green, blue = colormap_color(colormap, value)
                image[row, column] = RGBA{N0f8}(clamp(red, 0, 1), clamp(green, 0, 1), clamp(blue, 0, 1), 1)
            end
        end
    end
    return image
end

"""
    encode_png_base64(image)::Union{String,Nothing}

Encode an RGBA image as a base64 PNG for a `data:` URI, or `nothing` if no PNG writer is
available in this session.

Encoding goes through FileIO, which resolves ImageIO lazily; a JuliaC image or a stripped
environment may not have it, and an export that loses one heatmap is a better outcome than one
that throws.
"""
function encode_png_base64(image::Matrix{RGBA{N0f8}})::Union{String,Nothing}
    buffer = IOBuffer()
    try
        FileIO.save(FileIO.Stream{FileIO.format"PNG"}(buffer), image)
    catch exception
        @warn "SVG export could not encode a raster image; omitting it" exception = exception
        return nothing
    end
    return base64encode(take!(buffer))
end
