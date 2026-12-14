"""
    pixel_projection(projection_matrix, total_scale)::Mat4{Float32}

`projection_matrix` (which takes points) made to take device pixels instead, which is the space
glyphs are laid out and snapped in. A product rather than a division of the diagonal, so it holds
under a rotated projection (`Rotate`) as well as an axis-aligned one.
"""
pixel_projection(projection_matrix::Mat4{Float32}, total_scale::Float32)::Mat4{Float32} =
    projection_with_affine(projection_matrix, affine_scale(1.0f0 / total_scale))

draw_text(
    font_face::FontHandle,
    text::AbstractString,
    x::Float32,
    y::Float32,
    size_points::Real,
    projection_matrix::Mat4{Float32},
    color::Vec4{Float32};
    clip_bounds_points::Union{Rectangle,Nothing}=nothing
) = draw_text(current_backend(), font_face, text, x, y, size_points, projection_matrix, color;
    clip_bounds_points=clip_bounds_points)

# The default for every raster backend: shape the string into the glyph atlas. A backend that
# can carry text as text rather than as coverage (SVG) overrides this instead.
function draw_text(
    ::RenderBackend,
    font_face::FontHandle,
    text::AbstractString,
    x::Float32,
    y::Float32,
    size_points::Real,
    projection_matrix::Mat4{Float32},
    color::Vec4{Float32};
    clip_bounds_points::Union{Rectangle,Nothing}=nothing
)
    # Convert effective coordinates to pixel coordinates for crisp text rendering.
    # Scale coordinates by the same total factor used for glyph sizing so alignment calculations
    # match the glyph coordinate system (see `render_scale.jl` — this includes any ambient
    # content scale from an embedded subtree).
    total_scale = render_scale()
    pixel_x = x * total_scale
    pixel_y = y * total_scale

    # Round to whole pixels for crisp rendering, unless the ambient mode places text
    # continuously (see `text_raster.jl`)
    snapped_pixel_x = snap_text_position(pixel_x)
    snapped_pixel_y = snap_text_position(pixel_y)

    pixel_projection_matrix = pixel_projection(projection_matrix, total_scale)

    # Convert clip bounds from points to pixels if provided
    clip_px = if isnothing(clip_bounds_points)
        nothing
    else
        cb = clip_bounds_points
        (snap_text_position(cb.x * total_scale),
            snap_text_position(cb.y * total_scale),
            snap_text_position((cb.x + cb.width) * total_scale),
            snap_text_position((cb.y + cb.height) * total_scale))
    end

    batch = get_global_text_batch()
    return draw_text_batched(font_face, text, snapped_pixel_x, snapped_pixel_y, size_points, pixel_projection_matrix, color, batch; clip_bounds_px=clip_px)
end

"""
    draw_text_anchored(font_face, text, x, y, size_points, projection_matrix, color; anchor_x=:left, anchor_y=:baseline, clip_bounds_points=nothing)

Draw a single line of text with `(x, y)` interpreted as an anchor point on the text
instead of the left/baseline position `draw_text` uses.

- `anchor_x`: `:left`, `:center`, or `:right` edge of the text at `x`
- `anchor_y`: `:baseline`, `:top`, `:middle`, or `:bottom` of the text at `y`

Vertical metrics match `measure(TextView)`: line height is `size_points` and the
text block height is `size_points * 1.3 + 2`.
"""
function draw_text_anchored(
    font_face::FontHandle,
    text::AbstractString,
    x::Float32,
    y::Float32,
    size_points::Real,
    projection_matrix::Mat4{Float32},
    color::Vec4{Float32};
    anchor_x::Symbol=:left,
    anchor_y::Symbol=:baseline,
    clip_bounds_points::Union{Rectangle,Nothing}=nothing
)
    # Point-anchoring is box-alignment in a zero-size container: reuse the
    # offset helpers backing the Text component so the metrics stay in one place.
    if anchor_x !== :left
        text_width = measure_word_width_cached(font_face, text, size_points)
        x += calculate_horizontal_offset(0.0f0, text_width, anchor_x)
    end

    line_height = Float32(size_points)
    baseline_y = if anchor_y === :baseline
        y
    else
        # Single line: total text height matches TextView (line height + descender space)
        y + calculate_text_vertical_offset(0.0f0, line_height * 1.3f0, line_height, anchor_y)
    end

    return draw_text(font_face, text, x, baseline_y, size_points, projection_matrix, color; clip_bounds_points=clip_bounds_points)
end


"""
    draw_glyph_atlas_debug(atlas, x, y, scale, projection_matrix)

Draw the entire glyph atlas texture to the screen for debugging purposes.
This helps visualize what glyphs are actually stored in the atlas.
"""
draw_glyph_atlas_debug(atlas::GlyphAtlas, x::Float32, y::Float32, scale::Float32, projection_matrix::Mat4{Float32}) =
    draw_glyph_atlas_debug(current_backend(), atlas, x, y, scale, projection_matrix)

draw_glyph_atlas_debug(::RenderBackend, ::GlyphAtlas, ::Float32, ::Float32, ::Float32, ::Mat4{Float32}) = nothing

function draw_glyph_atlas_debug(
    ::GLBackend,
    atlas::GlyphAtlas,
    x::Float32, y::Float32,
    scale::Float32,
    projection_matrix::Mat4{Float32}
)
    atlas_width = Float32(atlas.width) * scale
    atlas_height = Float32(atlas.height) * scale

    positions = Point2f[
        Point2f(x, y + atlas_height),                 # Top-left
        Point2f(x + atlas_width, y + atlas_height),   # Top-right
        Point2f(x + atlas_width, y),                  # Bottom-right
        Point2f(x, y),                                # Bottom-left
    ]
    # The whole atlas, its coverage in white.
    texture_coordinates = (
        Vec2{Float32}(0.0f0, 1.0f0),
        Vec2{Float32}(1.0f0, 1.0f0),
        Vec2{Float32}(1.0f0, 0.0f0),
        Vec2{Float32}(0.0f0, 0.0f0),
    )
    white = Vec4{Float32}(1.0f0, 1.0f0, 1.0f0, 1.0f0)

    GL.bind(prog[])
    GL.gluniform(prog[], :mode, QUAD_MODE_GLYPH)
    GL.gluniform(prog[], :image, 0, ensure_atlas_texture!(atlas))
    GL.gluniform(prog[], :projection, projection_matrix)
    stream_base_quad!(positions, (white, white, white, white), texture_coordinates)
    return nothing
end



"""
Render all glyphs in the batch with a single draw call.
This is dramatically faster than individual glyph rendering.
"""
function render_glyph_batch!(
    batch::GlyphBatch,
    atlas_texture::GL.Texture,
    projection_matrix::Mat4{Float32},
    color::Vec4{Float32}
)
    if isempty(batch.positions)
        return  # Nothing to render
    end

    GL.bind(prog[])
    GL.gluniform(prog[], :mode, QUAD_MODE_GLYPH)
    GL.gluniform(prog[], :image, 0, atlas_texture)
    GL.gluniform(prog[], :projection, projection_matrix)

    # Every glyph is four vertices with the indices `(0, 1, 2)`, `(2, 3, 0)` from its first
    # (`add_glyph_to_batch!`), which is the quad stream's own pattern, so the whole batch goes through
    # the base program's stream in one draw, the colour in every vertex (`quad_stream.jl`).
    vertices = GLYPH_VERTEX_SCRATCH
    empty!(vertices)
    sizehint!(vertices, BASE_QUAD_STREAM.floats_per_vertex * length(batch.positions))
    for i in eachindex(batch.positions, batch.texture_coords)
        p = batch.positions[i]
        t = batch.texture_coords[i]
        push!(vertices, p[1], p[2], color[1], color[2], color[3], color[4], t[1], t[2])
    end
    draw_streamed_quads!(BASE_QUAD_STREAM, vertices, length(batch.positions) ÷ 4)
    return nothing
end

"""
Scratch for a glyph batch's interleaved vertices, reused by every draw.
"""
const GLYPH_VERTEX_SCRATCH = Float32[]

"""
Optimized batched text rendering function that collects all glyphs first,
then renders them in a single draw call. Much faster for large amounts of text.
"""
function draw_text_batched(
    font_face::FontHandle,
    text::AbstractString,
    x_px::Float32,
    y_px::Float32,
    size_points::Real,
    projection_matrix::Mat4{Float32},
    color::Vec4{Float32},
    batch::GlyphBatch=GlyphBatch();
    clip_bounds_px::Union{NTuple{4,Float32},Nothing}=nothing
)
    # Resolve the requested size to an atlas rasterization size plus a residual scale, at the full
    # device scale (window DPI/manual scale times any ambient content scale — see
    # `render_scale.jl`). Under the default mode `scale` is 1 and this is the old `round`.
    scaling = resolve_glyph_scaling(size_points)
    glyph_scale = scaling.scale

    atlas = get_glyph_atlas()
    current_x = 0.0f0  # Start at 0, will be transformed relative to origin
    prev_char::Union{Char,Nothing} = nothing
    # Clear the batch for reuse
    clear_batch!(batch)

    # Collect all glyphs in the batch
    for char in text
        # Handle kerning
        if prev_char !== nothing
            kx, _ = font_kerning(prev_char, char, font_face)
            current_x += scale_metric(Float32(kx), glyph_scale)
        end

        # Get glyph from atlas using pixel size for pixel coordinate rendering
        glyph_uv = get_or_insert_glyph!(atlas, font_face, char, scaling.pixelsize)
        advance, bearing_x, bearing_y = glyph_layout_metrics(font_face, char, glyph_uv, scaling)

        # Add to batch if it has content
        if glyph_uv.width > 0 && glyph_uv.height > 0
            # Calculate glyph position
            glyph_x = x_px + current_x + bearing_x
            glyph_y = y_px - bearing_y  # Negative because glyph bearing_y is upward

            # Snap glyph positions to pixel boundaries for crisp rendering
            snapped_glyph_x = snap_text_position(glyph_x)
            snapped_glyph_y = snap_text_position(glyph_y)

            quad_w = Float32(glyph_uv.width) * glyph_scale
            quad_h = Float32(glyph_uv.height) * glyph_scale

            if isnothing(clip_bounds_px)
                add_glyph_to_batch!(
                    batch,
                    snapped_glyph_x, snapped_glyph_y,
                    quad_w, quad_h,
                    glyph_uv.u_min, glyph_uv.v_min, glyph_uv.u_max, glyph_uv.v_max
                )
            else
                clip_x_min, clip_y_min, clip_x_max, clip_y_max = clip_bounds_px
                vis_x_min = max(snapped_glyph_x, clip_x_min)
                vis_x_max = min(snapped_glyph_x + quad_w, clip_x_max)
                vis_y_min = max(snapped_glyph_y, clip_y_min)
                vis_y_max = min(snapped_glyph_y + quad_h, clip_y_max)

                if vis_x_min < vis_x_max && vis_y_min < vis_y_max
                    inv_w = 1.0f0 / quad_w
                    inv_h = 1.0f0 / quad_h
                    du = glyph_uv.u_max - glyph_uv.u_min
                    dv = glyph_uv.v_max - glyph_uv.v_min
                    u_vis_min = glyph_uv.u_min + (vis_x_min - snapped_glyph_x) * inv_w * du
                    u_vis_max = glyph_uv.u_min + (vis_x_max - snapped_glyph_x) * inv_w * du
                    v_vis_min = glyph_uv.v_min + (vis_y_min - snapped_glyph_y) * inv_h * dv
                    v_vis_max = glyph_uv.v_min + (vis_y_max - snapped_glyph_y) * inv_h * dv
                    add_glyph_to_batch!(
                        batch,
                        vis_x_min, vis_y_min,
                        vis_x_max - vis_x_min, vis_y_max - vis_y_min,
                        u_vis_min, v_vis_min, u_vis_max, v_vis_max
                    )
                end
            end
        end

        # Advance position
        current_x += advance
        prev_char = char
    end

    # Render the entire batch
    gl_active() && render_glyph_batch!(batch, ensure_atlas_texture!(atlas), projection_matrix, color)

    return batch  # Return for potential reuse
end

"""
Multi-line batched text rendering that collects all lines into a single batch.
This provides maximum performance for rendering multiple lines of text.

An optional `clip_bounds_points` tuple `(x, y, width, height)` (in points) can be
provided. Glyphs that overlap the boundary are clipped: both the quad geometry and
the atlas UV coordinates are trimmed proportionally, so partial characters are
rendered correctly rather than being fully omitted.
"""
draw_multiline_text_batched(
    font_face::FontHandle,
    lines::Vector{String},
    x_positions::Vector{Float32},
    y_positions::Vector{Float32},
    size_points::Real,
    projection_matrix_points::Mat4{Float32},
    color::Vec4{Float32},
    batch::GlyphBatch=GlyphBatch();
    clip_bounds_points::Union{Rectangle,Nothing}=nothing
) = draw_multiline_text_batched(current_backend(), font_face, lines, x_positions, y_positions,
    size_points, projection_matrix_points, color, batch; clip_bounds_points=clip_bounds_points)

# See `draw_text`: the atlas path is the raster default, overridden by vector backends.
function draw_multiline_text_batched(
    ::RenderBackend,
    font_face::FontHandle,
    lines::Vector{String},
    x_positions::Vector{Float32},
    y_positions::Vector{Float32},
    size_points::Real,
    projection_matrix_points::Mat4{Float32},
    color::Vec4{Float32},
    batch::GlyphBatch=GlyphBatch();
    clip_bounds_points::Union{Rectangle,Nothing}=nothing
)
    # Use pixel-based scaling for crisp rendering (matches draw_text_batched)
    total_scale = render_scale()
    scaling = resolve_glyph_scaling(size_points)
    glyph_scale = scaling.scale

    # Convert position arrays from effective coordinates to pixel coordinates
    # (matches draw_text coordinate conversion)
    pixel_x_positions = [snap_text_position(x * total_scale) for x in x_positions]
    pixel_y_positions = [snap_text_position(y * total_scale) for y in y_positions]

    # Pre-compute clip bounds in pixel space (if provided)
    clip_x_min_px = clip_x_max_px = clip_y_min_px = clip_y_max_px = 0.0f0
    has_clip = !isnothing(clip_bounds_points)
    if has_clip
        clip_x_min_px = snap_text_position(clip_bounds_points.x * total_scale)
        clip_y_min_px = snap_text_position(clip_bounds_points.y * total_scale)
        clip_x_max_px = snap_text_position((clip_bounds_points.x + clip_bounds_points.width) * total_scale)
        clip_y_max_px = snap_text_position((clip_bounds_points.y + clip_bounds_points.height) * total_scale)
    end

    pixel_projection_matrix = pixel_projection(projection_matrix_points, total_scale)

    atlas = get_glyph_atlas()

    # Clear the batch for reuse
    clear_batch!(batch)

    # Process all lines and collect all glyphs into the batch
    for (line_idx, line) in enumerate(lines)
        if line_idx > length(pixel_x_positions) || line_idx > length(pixel_y_positions)
            break
        end

        line_origin_x = pixel_x_positions[line_idx]
        line_origin_y = pixel_y_positions[line_idx]
        current_x = 0.0f0  # Start at 0, will be transformed relative to line origin
        prev_char::Union{Char,Nothing} = nothing

        # Process each character in this line
        for char in line
            # Handle kerning
            if prev_char !== nothing
                kx, _ = font_kerning(prev_char, char, font_face)
                current_x += scale_metric(Float32(kx), glyph_scale)
            end

            # Get glyph from atlas using pixel size (matches other text functions)
            glyph_uv = get_or_insert_glyph!(atlas, font_face, char, scaling.pixelsize)
            advance, bearing_x, bearing_y = glyph_layout_metrics(font_face, char, glyph_uv, scaling)

            # Calculate glyph position (always, so advance stays correct)
            glyph_x = line_origin_x + current_x + bearing_x
            glyph_y = line_origin_y - bearing_y  # Negative because glyph bearing_y is upward

            # Snap glyph positions to pixel boundaries for crisp rendering
            snapped_glyph_x = snap_text_position(glyph_x)
            snapped_glyph_y = snap_text_position(glyph_y)

            quad_w = Float32(glyph_uv.width) * glyph_scale
            quad_h = Float32(glyph_uv.height) * glyph_scale

            # Add to batch only if the glyph has renderable content
            if glyph_uv.width > 0 && glyph_uv.height > 0
                if !has_clip
                    # No clipping — add the full glyph quad
                    add_glyph_to_batch!(
                        batch,
                        snapped_glyph_x, snapped_glyph_y,
                        quad_w, quad_h,
                        glyph_uv.u_min, glyph_uv.v_min, glyph_uv.u_max, glyph_uv.v_max
                    )
                else
                    # Clip the glyph quad against the clip bounds.
                    # Compute the visible screen-space rectangle.
                    vis_x_min = max(snapped_glyph_x, clip_x_min_px)
                    vis_x_max = min(snapped_glyph_x + quad_w, clip_x_max_px)
                    vis_y_min = max(snapped_glyph_y, clip_y_min_px)
                    vis_y_max = min(snapped_glyph_y + quad_h, clip_y_max_px)

                    # Skip glyphs that are fully outside the clip region
                    if vis_x_min < vis_x_max && vis_y_min < vis_y_max
                        # Proportionally adjust UV coordinates to match the clipped geometry.
                        # u/v vary linearly across the glyph quad:
                        #   u = u_min + (x - x0) / w * (u_max - u_min)
                        #   v = v_min + (y - y0) / h * (v_max - v_min)
                        inv_w = 1.0f0 / quad_w
                        inv_h = 1.0f0 / quad_h
                        du = glyph_uv.u_max - glyph_uv.u_min
                        dv = glyph_uv.v_max - glyph_uv.v_min

                        u_vis_min = glyph_uv.u_min + (vis_x_min - snapped_glyph_x) * inv_w * du
                        u_vis_max = glyph_uv.u_min + (vis_x_max - snapped_glyph_x) * inv_w * du
                        v_vis_min = glyph_uv.v_min + (vis_y_min - snapped_glyph_y) * inv_h * dv
                        v_vis_max = glyph_uv.v_min + (vis_y_max - snapped_glyph_y) * inv_h * dv

                        add_glyph_to_batch!(
                            batch,
                            vis_x_min, vis_y_min,
                            vis_x_max - vis_x_min, vis_y_max - vis_y_min,
                            u_vis_min, v_vis_min, u_vis_max, v_vis_max
                        )
                    end
                end
            end

            # Advance position
            current_x += advance
            prev_char = char
        end
    end

    # Render the entire batch with all lines using pixel coordinate system
    gl_active() && render_glyph_batch!(batch, ensure_atlas_texture!(atlas), pixel_projection_matrix, color)

    return batch
end


