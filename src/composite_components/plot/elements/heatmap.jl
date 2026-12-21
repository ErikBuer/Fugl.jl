struct HeatmapElement <: AbstractPlotElement
    data::Matrix{Float32}
    x_range::Tuple{Float32,Float32}  # (min_x, max_x)
    y_range::Tuple{Float32,Float32}  # (min_y, max_y)
    colormap::Symbol  # :viridis, :plasma, :grayscale, etc.
    nan_color::Tuple{Float32,Float32,Float32,Float32}  # Color for NaN/invalid values
    background_color::Tuple{Float32,Float32,Float32,Float32}  # Background color
    value_range::Tuple{Float32,Float32}  # For color normalization
    label::String
    muted::Bool
    hovered::Bool
end

function HeatmapElement(
    data::Matrix{<:Real};
    x_range::Tuple{Real,Real}=(1, size(data, 2)),
    y_range::Tuple{Real,Real}=(1, size(data, 1)),
    colormap::Symbol=:viridis,
    nan_color::Tuple{Real,Real,Real,Real}=(1.0, 0.0, 1.0, 1.0),  # Magenta for NaN
    background_color::Tuple{Real,Real,Real,Real}=(0.0, 0.0, 0.0, 1.0),  # Black background
    value_range::Union{Nothing,Tuple{Real,Real}}=nothing,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)
    data_f32 = float32_data(data)
    x_range_f32 = (Float32(x_range[1]), Float32(x_range[2]))
    y_range_f32 = (Float32(y_range[1]), Float32(y_range[2]))
    nan_color_f32 = (Float32(nan_color[1]), Float32(nan_color[2]), Float32(nan_color[3]), Float32(nan_color[4]))
    background_color_f32 = (Float32(background_color[1]), Float32(background_color[2]), Float32(background_color[3]), Float32(background_color[4]))

    # Auto-detect value range if not provided. NaN cells are drawn in `nan_color`, not on the scale,
    # so they are left out of it — as `apply_colormap_to_matrix` leaves them out of the normalization.
    if value_range === nothing
        valid = Iterators.filter(!isnan, data_f32)
        value_range_f32 = isempty(valid) ? (0.0f0, 1.0f0) : extrema(valid)
    else
        value_range_f32 = (Float32(value_range[1]), Float32(value_range[2]))
    end

    return HeatmapElement(data_f32, x_range_f32, y_range_f32, colormap, nan_color_f32, background_color_f32, value_range_f32, label, muted, hovered)
end

"""
Create a new HeatmapElement from an existing element with keyword-based modifications.
"""
function HeatmapElement(elem::HeatmapElement;
    data=elem.data,
    x_range=elem.x_range,
    y_range=elem.y_range,
    colormap=elem.colormap,
    nan_color=elem.nan_color,
    background_color=elem.background_color,
    value_range=elem.value_range,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)
    return HeatmapElement(data, x_range, y_range, colormap, nan_color, background_color, value_range, label, muted, hovered)
end

"""
Toggle the muted state of a HeatmapElement.
"""
toggle_mute(elem::HeatmapElement) = HeatmapElement(elem; muted=(!elem.muted))

"""
Toggle the hovered state of a HeatmapElement.
"""
toggle_hover(elem::HeatmapElement) = HeatmapElement(elem; hovered=(!elem.hovered))

# Draw heatmap image with clipping to effective bounds (plot axes)
function draw_image_plot_clipped(
    element::HeatmapElement,
    data_to_screen::D,
    projection_matrix::Mat4{Float32},
    effective_bounds::Rectangle;
    anti_aliasing_width::Float32=1.5f0
) where {D}
    # Image data bounds
    x_min, x_max = element.x_range
    y_min, y_max = element.y_range

    # Clip image bounds to effective plot bounds
    clipped_x_min = max(x_min, effective_bounds.x)
    clipped_x_max = min(x_max, effective_bounds.x + effective_bounds.width)
    clipped_y_min = max(y_min, effective_bounds.y)
    clipped_y_max = min(y_max, effective_bounds.y + effective_bounds.height)

    # If completely clipped, nothing to draw
    if clipped_x_min >= clipped_x_max || clipped_y_min >= clipped_y_max
        return
    end

    # Calculate texture coordinates for the clipped region
    # Normalize to [0,1] based on original image bounds
    tex_x_min = (clipped_x_min - x_min) / (x_max - x_min)
    tex_x_max = (clipped_x_max - x_min) / (x_max - x_min)
    tex_y_min = (clipped_y_min - y_min) / (y_max - y_min)
    tex_y_max = (clipped_y_max - y_min) / (y_max - y_min)

    # Transform clipped corner points to screen coordinates
    bottom_left_x, bottom_left_y = data_to_screen(clipped_x_min, clipped_y_min)
    bottom_right_x, bottom_right_y = data_to_screen(clipped_x_max, clipped_y_min)
    top_left_x, top_left_y = data_to_screen(clipped_x_min, clipped_y_max)
    top_right_x, top_right_y = data_to_screen(clipped_x_max, clipped_y_max)

    # Use the generalized texture drawing function directly
    draw_matrix_with_colormap(
        current_backend(),
        element.data,
        element.colormap,
        element.value_range,
        element.nan_color,
        element.background_color,
        bottom_left_x, bottom_left_y,
        bottom_right_x, bottom_right_y,
        top_left_x, top_left_y,
        top_right_x, top_right_y,
        tex_x_min, tex_y_min,
        tex_x_max, tex_y_max,
        projection_matrix
    )
end

# Apply colormap and create texture
function apply_colormap_to_matrix(data::Matrix{Float32}, colormap_symbol::Symbol)
    height, width = size(data)

    # Find valid (non-NaN) values for normalization
    valid_data = data[.!isnan.(data)]

    if isempty(valid_data)
        # All NaN data - use special value to indicate NaN in texture
        normalized_data = fill(-1.0f0, size(data))  # Use -1 to indicate NaN
    else
        min_val, max_val = extrema(valid_data)

        if min_val == max_val
            normalized_data = fill(0.5f0, size(data))
        else
            normalized_data = similar(data)
            for i in eachindex(data)
                if isnan(data[i])
                    normalized_data[i] = -1.0f0  # Special value for NaN
                else
                    normalized_data[i] = (data[i] - min_val) / (max_val - min_val)
                end
            end
        end
    end

    # Always return normalized grayscale data - colormap will be applied in shader
    return normalized_data
end

function create_texture_from_matrix(matrix_data::Matrix{Float32})
    # Always create grayscale texture - colormap applied in shader
    texture = GL.Texture(matrix_data;
        minfilter=:nearest,
        magfilter=:nearest,
        x_repeat=:clamp_to_edge,
        y_repeat=:clamp_to_edge
    )
    return texture
end

"""
Colormap anchor points, as `(position, (red, green, blue))` pairs with position on `[0, 1]`.

These are the same stops the `texture.jl` fragment shader interpolates between. The shader
cannot read a Julia table — it is compiled GLSL — so the values are written out there as
literals; this table is what any CPU-side evaluation uses, and the two must be edited together.
See [`colormap_color`](@ref).
"""
const COLORMAP_STOPS = Dict{Symbol,Vector{Tuple{Float32,NTuple{3,Float32}}}}(
    :grayscale => [(0.0f0, (0.0f0, 0.0f0, 0.0f0)), (1.0f0, (1.0f0, 1.0f0, 1.0f0))],
    :viridis => [
        (0.0f0, (0.267f0, 0.004f0, 0.329f0)),
        (0.25f0, (0.229f0, 0.322f0, 0.545f0)),
        (0.5f0, (0.127f0, 0.563f0, 0.562f0)),
        (0.75f0, (0.208f0, 0.718f0, 0.394f0)),
        (1.0f0, (0.993f0, 0.906f0, 0.144f0)),
    ],
    :plasma => [
        (0.0f0, (0.050f0, 0.029f0, 0.527f0)),
        (0.33f0, (0.574f0, 0.104f0, 0.593f0)),
        (0.66f0, (0.897f0, 0.463f0, 0.094f0)),
        (1.0f0, (0.940f0, 0.975f0, 0.131f0)),
    ],
    :hot => [
        (0.0f0, (0.0f0, 0.0f0, 0.0f0)),
        (0.33f0, (1.0f0, 0.0f0, 0.0f0)),
        (0.66f0, (1.0f0, 1.0f0, 0.0f0)),
        (1.0f0, (1.0f0, 1.0f0, 1.0f0)),
    ],
)

"""
    colormap_color(colormap::Symbol, t::Real)::NTuple{3,Float32}

Evaluate a colormap on the CPU by interpolating [`COLORMAP_STOPS`](@ref).

Unknown colormap names fall back to grayscale, matching the shader's `else` branch.
"""
function colormap_color(colormap::Symbol, t::Real)::NTuple{3,Float32}
    stops = get(COLORMAP_STOPS, colormap, COLORMAP_STOPS[:grayscale])
    position = clamp(Float32(t), 0.0f0, 1.0f0)

    for index in 1:(length(stops)-1)
        lower_position, lower_color = stops[index]
        upper_position, upper_color = stops[index+1]
        if position <= upper_position
            span = upper_position - lower_position
            fraction = span > 0.0f0 ? (position - lower_position) / span : 0.0f0
            return ntuple(channel -> lower_color[channel] +
                                     fraction * (upper_color[channel] - lower_color[channel]), 3)
        end
    end
    return stops[end][2]
end

# Convert colormap symbol to integer for shader uniform
function colormap_to_int(colormap::Symbol)::Int32
    if colormap == :grayscale
        return 0
    elseif colormap == :viridis
        return 1
    elseif colormap == :plasma
        return 2
    elseif colormap == :hot
        return 3
    else
        return 0  # Default to grayscale
    end
end