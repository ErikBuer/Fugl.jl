"""
    float32_data(values) -> Array{Float32}

Plot data as an element stores it: `values` itself when it is already a `Float32` array, a
`Float32` copy otherwise.

Not copied, because an element is rebuilt on every frame: copying a million-point trace each time
was tens of megabytes a frame, and handed the element a new array every frame, which the plot's
render-cache hash, going by array identity, took for new data every time. The element shares the
caller's array, so a change the caller makes to it in place is drawn on the next frame — the
buffers it uploads are keyed on the data's contents (`polyline_data_hash`), not its identity. Fugl
never writes into an element's data.
"""
float32_data(values::Array{Float32}) = values
float32_data(values::AbstractArray{<:Real}) = Float32.(values)

"""
    finite_extrema(values) -> (min, max)

Smallest and largest finite value, ignoring NaN and Inf. Returns `(NaN32, NaN32)` when there is
nothing finite to report.

`extrema` cannot be used on plot data because NaN *propagates*: one missing sample anywhere in a
trace makes the whole reduction NaN, `get_element_bounds` then reports NaN bounds, and
`calculate_bounds_from_elements` — which treats NaN bounds as "this element opts out of
auto-scaling" — silently drops the trace from the axis calculation. A single gap in an otherwise
ordinary sweep was enough to make an auto-scaled plot fall back to its 0..1 default box and draw
the trace off-screen.

Infinities are excluded on the same reasoning: they cannot be plotted, and letting one into the
bounds collapses every finite point onto one pixel.
"""
finite_extrema(values::AbstractVector{<:Real})::Tuple{Float32,Float32} = finite_extrema_exact(values)

function finite_extrema_exact(values::AbstractVector{<:Real})::Tuple{Float32,Float32}
    min_value = Inf32
    max_value = -Inf32
    @inbounds for value in values
        isfinite(value) || continue
        v = Float32(value)
        v < min_value && (min_value = v)
        v > max_value && (max_value = v)
    end
    min_value > max_value && return (NaN32, NaN32)
    return (min_value, max_value)
end

# A plot trace: sixteen running minima and maxima, which the compiler turns into vector
# instructions, about twenty times faster than `finite_extrema_exact` on a million points — this runs on
# every frame for every auto-scaled trace. It leans on NaN comparing false, so a NaN is never
# taken; an infinity would be, so a result touching one is worked out again, exactly, by
# `finite_extrema_exact`. Data holding an infinity is rare enough to pay for both passes.
function finite_extrema(values::Vector{Float32})::Tuple{Float32,Float32}
    n = length(values)
    i = 0
    Base.Cartesian.@nexprs 16 k -> (low_k = Inf32; high_k = -Inf32)
    @inbounds while i + 16 <= n
        Base.Cartesian.@nexprs 16 k -> begin
            value = values[i+k]
            low_k = ifelse(value < low_k, value, low_k)
            high_k = ifelse(value > high_k, value, high_k)
        end
        i += 16
    end
    low = min(Base.Cartesian.@ntuple(16, k -> low_k)...)
    high = max(Base.Cartesian.@ntuple(16, k -> high_k)...)
    @inbounds for j in (i+1):n
        value = values[j]
        value < low && (low = value)
        value > high && (high = value)
    end
    (isinf(low) || isinf(high)) && return finite_extrema_exact(values)
    low > high && return (NaN32, NaN32)
    return (low, high)
end

"""
Helper function to extract data bounds from any plot element
"""
function get_element_bounds(element::AbstractPlotElement)::Tuple{Float32,Float32,Float32,Float32}
    if element isa LinePlotElement || element isa ScatterPlotElement || element isa StemPlotElement
        if !isempty(element.x_data) && !isempty(element.y_data)
            # NaN-skipping, so a trace with missing samples still contributes its real extent to
            # the axes — see `finite_extrema`.
            min_x, max_x = finite_extrema(element.x_data)
            min_y, max_y = finite_extrema(element.y_data)
            # A trace that is *entirely* missing has no extent to contribute; NaN bounds are the
            # established way for an element to opt out of auto-scaling, so pass that through.
            (isnan(min_x) || isnan(min_y)) && return (NaN32, NaN32, NaN32, NaN32)
            return (min_x, max_x, min_y, max_y)
        end
    elseif element isa HeatmapElement
        min_x, max_x = element.x_range
        min_y, max_y = element.y_range
        return (min_x, max_x, min_y, max_y)
    elseif element isa VerticalColorbar
        # For vertical colorbar: thin width (0-1), height matches value range
        min_val, max_val = element.value_range
        return (0.0f0, 1.0f0, min_val, max_val)
    elseif element isa HorizontalColorbar
        # For horizontal colorbar: width matches value range, thin height (0-1)
        min_val, max_val = element.value_range
        return (min_val, max_val, 0.0f0, 1.0f0)
    end
    return (0.0f0, 1.0f0, 0.0f0, 1.0f0)  # Default bounds
end

"""
    generate_tick_positions(min_val, max_val, approx_num_ticks=8; format=NUMERIC_TICKS)

Reasonable tick positions for one axis over `min_val … max_val`, in data coordinates.

`format` decides what "reasonable" means: the default decimal grid, or fractions of a unit for an
axis read in multiples of a constant (see [`UnitTickFormat`](@ref)). Positions and labels come from
the same format on purpose — a label reading `π/2` is only true if the tick was placed there.
"""
generate_tick_positions(min_val::Float32, max_val::Float32, approx_num_ticks::Int=8;
    format::AbstractTickFormat=NUMERIC_TICKS)::Vector{Float32} =
    tick_positions(format, min_val, max_val, approx_num_ticks)

"""
    fitted_tick_count(format, min_val, max_val, span_points, label_extent; gap=8) -> Int

The tick count to ask `generate_tick_positions` for so that neighbouring labels do not overlap on an
axis `span_points` long. `label_extent(ticks)` is the room one label takes along the axis (the widest
label on an x axis, the text height on a y axis). Fewer ticks are asked for until they fit, so the
format still rounds the spacing to a readable step — a crowded `0.995, 1.0, 1.005` becomes
`0.99, 1.0, 1.01` rather than every other label of the crowded set. At the coarsest it gives up and
returns the smallest count; a plot that small has no room for labels at all.
"""
function fitted_tick_count(format::AbstractTickFormat, min_val::Float32, max_val::Float32,
    span_points::Float32, label_extent; gap::Float32=8.0f0)::Int
    (max_val > min_val && span_points > 0) || return 8
    for count in 8:-1:2
        ticks = tick_positions(format, min_val, max_val, count)
        length(ticks) < 2 && return count
        spacing = span_points * (ticks[2] - ticks[1]) / (max_val - min_val)
        spacing >= label_extent(ticks) + gap && return count
    end
    return 2
end


const SUPERSCRIPT_DIGITS = ('⁰', '¹', '²', '³', '⁴', '⁵', '⁶', '⁷', '⁸', '⁹')

"""
Convert an integer exponent to a unicode superscript string, e.g. `-3` → `"⁻³"`.
"""
function superscript_exponent(n::Integer)::String
    io = IOBuffer()
    n < 0 && print(io, '⁻')
    for d in string(abs(n))
        print(io, SUPERSCRIPT_DIGITS[d-'0'+1])
    end
    return String(take!(io))
end

"""
Number of decimals needed to represent values spaced `step` apart without
collapsing adjacent values onto the same string, e.g. `0.25` → 2, `0.1` → 1.
"""
function step_decimals(step::Float64)::Int
    step <= 0.0 && return 2
    d = max(0, ceil(Int, -log10(step) - 1e-9))
    # Increase until the step is (nearly) an integer multiple of 10^-d,
    # so e.g. a step of 0.25 gets 2 decimals, not 1. The tolerance is loose
    # enough to absorb Float32 noise accumulated during tick generation.
    while d < 12
        scaled = step * exp10(d)
        isapprox(scaled, round(scaled); rtol=1e-4, atol=1e-4) && break
        d += 1
    end
    return d
end

"""
    resolve_tick_offset(ticks::Vector{Float32}, significant_digits::Int, format=NUMERIC_TICKS)::Float64

Common offset to subtract from tick values before formatting; `0.0` when none
is needed. When ticks sit on a large shared value with comparatively tiny
spacing (deep zoom), no significant-digit budget can keep the labels short and
distinct — the offset is then displayed once as an axis annotation (see
[`format_axis_offset`](@ref)) and each tick label shows only `value - offset`.

The offset is the first tick exactly, so the residuals are clean multiples of
the tick step (`0`, `step`, `2·step`, …) and stay short.

Axis formats that label ticks in units of a constant never take an offset (see
[`allows_tick_offset`](@ref)): a residual written as a fraction of π would read as an absolute
position on the axis.
"""
function resolve_tick_offset(ticks::Vector{Float32}, significant_digits::Int,
    format::AbstractTickFormat=NUMERIC_TICKS)::Float64
    allows_tick_offset(format) || return 0.0
    length(ticks) < 2 && return 0.0
    step = Float64(ticks[2]) - Float64(ticks[1])
    step <= 0.0 && return 0.0
    magnitude = max(abs(Float64(ticks[1])), abs(Float64(ticks[end])))
    magnitude == 0.0 && return 0.0

    # Digits needed to write the largest tick at the step's resolution
    needed = floor(Int, log10(magnitude)) - floor(Int, log10(step)) + 1
    needed <= max(significant_digits, 1) && return 0.0

    return Float64(ticks[1])
end

"""
    tick_label_strings(ticks::Vector{Float32}, significant_digits::Int; format=NUMERIC_TICKS)
    tick_label_strings(ticks::Vector{Float32}, significant_digits::Int, format)

Produce the label string for every tick, plus the factored-out axis offset
(`0.0` when none is active). Single source of truth for tick label text: the
axis renderer draws these strings and the layout measures them, so the space
reserved for labels always matches what is drawn.

A format whose type is a `Union` where it is called goes in the third place, not as `format=`: a
call is split into one per type only over its arguments, and a keyword whose value could be one of
several types leaves the call to run-time dispatch, which `juliac --trim` cannot compile.
"""
tick_label_strings(ticks::Vector{Float32}, significant_digits::Int;
    format::AbstractTickFormat=NUMERIC_TICKS)::Tuple{Vector{String},Float64} =
    tick_label_strings(ticks, significant_digits, format)

function tick_label_strings(ticks::Vector{Float32}, significant_digits::Int,
    format::AbstractTickFormat)::Tuple{Vector{String},Float64}
    offset = resolve_tick_offset(ticks, significant_digits, format)
    return axis_tick_labels(format, ticks, significant_digits; offset=offset), offset
end

"""
Format a factored-out axis offset for its annotation, e.g. `"+0.06682935"`.
Shown at full step resolution — the tick labels are exact residuals from this
value, so rounding it would misreport the axis.
"""
function format_axis_offset(offset::Float64, step::Float64)::String
    digits = floor(Int, log10(abs(offset))) - floor(Int, log10(abs(step))) + 3
    text = format_tick_label(offset, max(digits, 1))
    return offset > 0 ? "+" * text : text
end

"""
    format_tick_label(value::Real, significant_digits::Int; step=nothing, max_leading_zeros=1, format=NUMERIC_TICKS)::String

Format one tick value the way `format` writes its axis; the default is the plain decimal style
described below, and a [`UnitTickFormat`](@ref) writes fractions of its unit instead.

Format a tick value with at most `significant_digits` significant digits.
Values use plain decimal notation while the integer part stays within the
significant-digit budget; values too large for that, or with more than
`max_leading_zeros` zeros between the decimal point and the first significant
digit (e.g. `0.008917` at the default of 1), use scientific notation `m×10ⁿ`
with a unicode superscript exponent.

When `step` (the spacing between adjacent ticks) is given, labels always carry
enough digits to keep adjacent ticks distinct, even where that exceeds
`significant_digits`.
"""
format_tick_label(value::Real, significant_digits::Int; step::Union{Real,Nothing}=nothing,
    max_leading_zeros::Int=1, format::AbstractTickFormat=NUMERIC_TICKS)::String =
    tick_label(format, value, significant_digits; step=step, max_leading_zeros=max_leading_zeros)

"""
The plain decimal / scientific rendering of a tick value — the body of `format_tick_label`'s
documented behaviour, and what every axis format falls back to for a value it cannot write in its
own units.
"""
function format_numeric_tick_label(value::Real, significant_digits::Int; step::Union{Real,Nothing}=nothing, max_leading_zeros::Int=1)::String
    v = Float64(value)
    (isnan(v) || isinf(v)) && return string(v)
    v == 0.0 && return "0"
    # Values far below the tick resolution are zero plus float noise
    step !== nothing && abs(v) < abs(Float64(step)) * 1e-2 && return "0"

    sig = max(significant_digits, 1)
    exponent = floor(Int, log10(abs(v)))

    # Zeros between the decimal point and the first significant digit (0 for |v| ≥ 0.1)
    leading_zeros = max(-exponent - 1, 0)

    # Plain decimal notation while the integer part fits the budget and the
    # leading zeros stay readable
    if leading_zeros <= max_leading_zeros && exponent < sig
        decimals = step === nothing ? clamp(sig - 1 - exponent, 0, 12) : step_decimals(Float64(step))
        if step !== nothing
            # Ticks may sit off the step grid (e.g. 0.5, 1.5, … with step 1):
            # add decimals until the label is faithful to the value
            while decimals < 12 && abs(round(v, digits=decimals) - v) > Float64(step) * 1e-3
                decimals += 1
            end
        end
        rounded = round(v, digits=decimals)
        if rounded != 0.0
            return decimals == 0 ? string(round(Int, v)) : string(rounded)
        end
    end

    # Scientific notation: m×10ⁿ
    mantissa = v / exp10(exponent)
    decimals = if step === nothing
        clamp(sig - 1, 0, 12)
    else
        # Enough mantissa decimals to resolve the tick spacing
        clamp(exponent - floor(Int, log10(Float64(step)) + 1e-9), 0, 12)
    end
    m = round(mantissa, digits=decimals)
    if abs(m) >= 10.0  # Rounding pushed the mantissa into the next decade
        m /= 10.0
        exponent += 1
    end
    # Integer mantissas drop the superfluous ".0" (1×10⁻⁵, not 1.0×10⁻⁵)
    m_str = (decimals == 0 || m == round(m)) ? string(round(Int, m)) : string(m)
    return string(m_str, "×10", superscript_exponent(exponent))
end

"""
Cull point data to only include points within the specified bounds.
Returns culled x and y data arrays.
"""
function cull_point_data(x_data::Vector{Float32}, y_data::Vector{Float32},
    x_min::Float32, x_max::Float32, y_min::Float32, y_max::Float32)
    if length(x_data) != length(y_data)
        return Float32[], Float32[]
    end

    culled_x = Float32[]
    culled_y = Float32[]

    for i in 1:length(x_data)
        x_val = x_data[i]
        y_val = y_data[i]

        # Include point if it's within bounds
        if x_val >= x_min && x_val <= x_max && y_val >= y_min && y_val <= y_max
            push!(culled_x, x_val)
            push!(culled_y, y_val)
        end
    end

    return culled_x, culled_y
end