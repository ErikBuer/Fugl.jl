"""
Supertype of the axis tick strategies. A format decides two things for an axis: where the ticks go
(`tick_positions`) and what each one is called (`tick_label`).
"""
abstract type AbstractTickFormat end

# Documented below with its methods.
struct LogTickFormat <: AbstractTickFormat end

"""
Plain numbers on a decimal grid, in the significant-digit / scientific-notation style of
[`format_tick_label`](@ref). The default for every axis.
"""
struct NumericTickFormat <: AbstractTickFormat end

const NUMERIC_TICKS = NumericTickFormat()

"""
    UnitTickFormat(unit, symbol; max_denominator=16)

Ticks on fractions of `unit`, labelled with `symbol`: `π/2`, `-3π/4`, `2π`. `unit` is in data
coordinates, so an axis in radians uses `unit = π` and a tick drawn at data value `1.5707963` is
labelled `π/2`.

A tick that is not a *simple* fraction of the unit falls back to a decimal multiple — `0.37π`,
`0.0125π` — and `max_denominator` is where that line is drawn. The cap is about readability, not
precision: `39π/80` is exactly right and still worse to read than `0.4875π`, so a zoom deep enough
to need eightieths gets decimals instead.

`symbol` must be an atomic name: it is written with a coefficient in front and a divisor behind it,
so a composite like `"2π"` would come out as the unreadable `2π/2`. Use `"τ"` for a turn.
"""
struct UnitTickFormat <: AbstractTickFormat
    unit::Float64
    symbol::String
    max_denominator::Int
end

UnitTickFormat(unit::Real, symbol::AbstractString; max_denominator::Integer=16) =
    UnitTickFormat(Float64(unit), String(symbol), Int(max_denominator))

"""
    PiTicks()

The [`UnitTickFormat`](@ref) for an axis in radians: ticks on fractions of π, labelled `π`.
"""
PiTicks() = UnitTickFormat(Float64(pi), "π")

"""
    TurnTicks()

Ticks on fractions of a full turn, labelled `τ` — for an axis read in whole revolutions (a
normalized frequency in cycles, a wrapped phase counted in turns).
"""
TurnTicks() = UnitTickFormat(2 * Float64(pi), "τ")

"""
    AnyTickFormat(format)

A tick format of any type, as a style holds one: the format beside its `tick_positions`,
`minor_tick_positions`, `tick_label` and `axis_tick_labels`, each a `Callback` compiled for the
format's own type when it is wrapped, as `AnyView` holds a view. A call on a style's format is then
static, which `juliac --trim` needs, and a format of the application's own — a subtype of
`AbstractTickFormat` with `tick_positions` and `tick_label` methods — is held as Fugl's are. Styles
wrap what they are given.
"""
struct AnyTickFormat <: AbstractTickFormat
    format::Any
    positions::Callback{Vector{Float32},Tuple{Float32,Float32,Int}}
    minor_positions::Callback{Vector{Float32},Tuple{Float32,Float32,Int}}
    label::Callback{String,Tuple{Float64,Int,Float64,Int}}               # value, digits, step (NaN: none), leading zeros
    axis_labels::Callback{Vector{String},Tuple{Vector{Float32},Int,Float64}}  # ticks, digits, offset
    allows_offset::Bool
end

AnyTickFormat(format::AnyTickFormat) = format

function AnyTickFormat(format::F) where {F<:AbstractTickFormat}
    # Two calls rather than `step=isnan(step) ? nothing : step`: a keyword that may be either is a
    # call dispatched at run time.
    label(value::Float64, digits::Int, step::Float64, leading_zeros::Int) = isnan(step) ?
        tick_label(format, value, digits; max_leading_zeros=leading_zeros) :
        tick_label(format, value, digits; step=step, max_leading_zeros=leading_zeros)
    return AnyTickFormat(format,
        Callback{Vector{Float32},Tuple{Float32,Float32,Int}}(
            (low, high, count) -> tick_positions(format, low, high, count)),
        Callback{Vector{Float32},Tuple{Float32,Float32,Int}}(
            (low, high, count) -> minor_tick_positions(format, low, high, count)),
        Callback{String,Tuple{Float64,Int,Float64,Int}}(label),
        Callback{Vector{String},Tuple{Vector{Float32},Int,Float64}}(
            (ticks, digits, offset) -> axis_tick_labels(format, ticks, digits; offset=offset)),
        allows_tick_offset(format))
end

Base.convert(::Type{AnyTickFormat}, format::AbstractTickFormat) = AnyTickFormat(format)
Base.convert(::Type{AnyTickFormat}, format::AnyTickFormat) = format

"""
    NegatedTickFormat(inner=NUMERIC_TICKS)

An axis that grows *downward*: the data is plotted negated, and every tick is placed and labelled by
`inner` as the value it stands for. A loss or a depth reads naturally this way — a path-loss curve
falls to the right, and its axis still says 90, 100, 110 rather than -90, -100, -110.

Only the axis is turned over. The plot's data, range, zoom and pan are all in the negated values,
which is what lets every other part of a plot stay unaware of it.
"""
struct NegatedTickFormat <: AbstractTickFormat
    inner::AnyTickFormat
end

NegatedTickFormat() = NegatedTickFormat(NUMERIC_TICKS)

"""The value a tick of a negated axis stands for: `0 - v`, so a tick at zero is not labelled `-0`."""
negated_tick_value(value::Real) = zero(value) - value

"""
Whether an axis using this format may factor a large common value out of its tick labels (see
[`resolve_tick_offset`](@ref)). Only numeric axes may: an offset annotation plus fractional labels
would be read as fractions of the unit when they are really residuals.
"""
allows_tick_offset(::AbstractTickFormat)::Bool = false
allows_tick_offset(::NumericTickFormat)::Bool = true
allows_tick_offset(format::AnyTickFormat)::Bool = format.allows_offset

# A held format answers through what it was wrapped with.
tick_positions(format::AnyTickFormat, min_val::Float32, max_val::Float32, approx_num_ticks::Int)::Vector{Float32} =
    format.positions(min_val, max_val, approx_num_ticks)
minor_tick_positions(format::AnyTickFormat, min_val::Float32, max_val::Float32, approx_num_ticks::Int)::Vector{Float32} =
    format.minor_positions(min_val, max_val, approx_num_ticks)
tick_label(format::AnyTickFormat, value::Real, significant_digits::Int;
    step::Union{Real,Nothing}=nothing, max_leading_zeros::Int=1)::String =
    format.label(Float64(value), significant_digits, step === nothing ? NaN : Float64(step), max_leading_zeros)
axis_tick_labels(format::AnyTickFormat, ticks::Vector{Float32}, significant_digits::Int;
    offset::Float64=0.0)::Vector{String} = format.axis_labels(ticks, significant_digits, offset)

# ── Tick positions ───────────────────────────────────────────────────────────

"""
Step sizes a unit axis is allowed to use, as fractions of the unit. Scaled by powers of ten for
ranges far from the unit's own size, so the same table serves an axis spanning `0 … π` and one
spanning `0 … 400π`.
"""
const UNIT_TICK_STEP_FRACTIONS = Rational{Int}[
    1//12, 1//8, 1//6, 1//4, 1//3, 1//2, 1//1, 2//1, 3//1, 4//1, 6//1, 8//1, 12//1
]

"""
The step (in units) a unit axis uses when it wants ticks roughly `raw` units apart: the smallest
allowed fraction no smaller than `raw`, so the axis gets at most the requested number of ticks.
"""
function unit_tick_step(raw::Float64)::Float64
    (isfinite(raw) && raw > 0.0) || return 0.0
    decade = 1.0
    largest = Float64(last(UNIT_TICK_STEP_FRACTIONS))
    smallest = Float64(first(UNIT_TICK_STEP_FRACTIONS))
    while raw / decade > largest
        decade *= 10.0
    end
    while raw / decade < smallest
        decade /= 10.0
    end
    scaled = raw / decade
    for fraction in UNIT_TICK_STEP_FRACTIONS
        Float64(fraction) >= scaled * (1 - 1e-9) && return Float64(fraction) * decade
    end
    return largest * decade
end

"""
    tick_positions(format, min_val, max_val, approx_num_ticks) -> Vector{Float32}

Tick positions for one axis, in data coordinates. `approx_num_ticks` is a target, not a promise —
both formats round the spacing to a readable step and take however many ticks that yields.
"""
function tick_positions(::NumericTickFormat, min_val::Float32, max_val::Float32, approx_num_ticks::Int)::Vector{Float32}
    min_val >= max_val && return Float32[]

    range_val = max_val - min_val
    raw_step = range_val / approx_num_ticks

    magnitude = 10.0f0^floor(log10(raw_step))
    normalized_step = raw_step / magnitude

    nice_step = if normalized_step <= 1.0f0
        1.0f0
    elseif normalized_step <= 2.0f0
        2.0f0
    elseif normalized_step <= 5.0f0
        5.0f0
    else
        10.0f0
    end

    step = nice_step * magnitude

    ticks = Float32[]
    current_tick = ceil(min_val / step) * step
    while current_tick <= max_val
        push!(ticks, current_tick)
        current_tick += step
    end
    return ticks
end

function tick_positions(format::UnitTickFormat, min_val::Float32, max_val::Float32, approx_num_ticks::Int)::Vector{Float32}
    min_val >= max_val && return Float32[]
    (isfinite(format.unit) && format.unit > 0) || return tick_positions(NUMERIC_TICKS, min_val, max_val, approx_num_ticks)

    low = Float64(min_val)
    high = Float64(max_val)
    step = unit_tick_step((high - low) / format.unit / approx_num_ticks) * format.unit
    (isfinite(step) && step > 0) || return tick_positions(NUMERIC_TICKS, min_val, max_val, approx_num_ticks)

    # Tolerance of a thousandth of a step, so a boundary that is the tick value plus float noise
    # still gets its tick rather than losing the end of the axis.
    slack = step * 1e-3
    first_index = ceil(Int, (low - slack) / step)
    last_index = floor(Int, (high + slack) / step)

    ticks = Float32[]
    for index in first_index:last_index
        push!(ticks, Float32(index * step))
    end
    return ticks
end

# The inner format's ticks over the negated range, so they land on its round numbers.
tick_positions(format::NegatedTickFormat, min_val::Float32, max_val::Float32, approx_num_ticks::Int)::Vector{Float32} =
    reverse!(Float32[negated_tick_value(tick) for tick in
        tick_positions(format.inner, negated_tick_value(max_val), negated_tick_value(min_val), approx_num_ticks)])

# ── Tick labels ──────────────────────────────────────────────────────────────

"""
    tick_label(format, value, significant_digits; step=nothing) -> String

The label for one tick. `step` is the spacing to adjacent ticks where it is known, which both
formats use to decide how much resolution a label needs.
"""
tick_label(::NumericTickFormat, value::Real, significant_digits::Int;
    step::Union{Real,Nothing}=nothing, max_leading_zeros::Int=1)::String =
    format_numeric_tick_label(value, significant_digits; step=step, max_leading_zeros=max_leading_zeros)

function tick_label(format::UnitTickFormat, value::Real, significant_digits::Int;
    step::Union{Real,Nothing}=nothing, max_leading_zeros::Int=1)::String
    (isfinite(format.unit) && format.unit > 0) ||
        return format_numeric_tick_label(value, significant_digits; step=step, max_leading_zeros=max_leading_zeros)

    multiple = Float64(value) / format.unit
    step_multiple = step === nothing ? nothing : abs(Float64(step)) / format.unit

    abs(multiple) <= unit_zero_tolerance(step_multiple) && return "0"

    fraction = unit_fraction_of(format, multiple, step_multiple)
    fraction === nothing && return unit_decimal_label(format, multiple, significant_digits, step_multiple, max_leading_zeros)
    return unit_fraction_label(fraction, format.symbol)
end

"""
Below this a multiple is the axis's zero plus float noise, and its label is `"0"` rather than a
vanishing fraction.
"""
unit_zero_tolerance(step_multiple::Union{Real,Nothing})::Float64 =
    step_multiple === nothing ? 1e-9 : Float64(step_multiple) * 1e-3

"""
`multiple` as a simple fraction of the unit, or `nothing` when it is not one.

A tick value arrives as a `Float32` that has been through a multiplication, so "is this an exact
fraction" has to be asked with room for a few ULPs — and with no more room than that, or `0.37`
comes back as `27/73`. The denominator cap is a readability bound, not a precision one: see
[`UnitTickFormat`](@ref).
"""
function unit_fraction_of(format::UnitTickFormat, multiple::Float64,
    step_multiple::Union{Real,Nothing})::Union{Nothing,Rational{Int}}
    tolerance = max(abs(multiple), 1.0) * 1e-6
    step_multiple !== nothing && (tolerance = min(tolerance, Float64(step_multiple) * 0.25))

    fraction = rationalize(Int, multiple; tol=tolerance)
    (denominator(fraction) <= format.max_denominator && abs(multiple - fraction) <= tolerance) || return nothing
    return fraction
end

"""
How many units a tick is, in decimals — `0.4875π` — for the ticks no simple fraction fits.

Carries enough digits to write the *step*: a step of an eightieth needs four decimals, and the
significant-digit budget alone would collapse `0.4875π` and `0.5π` toward each other.
"""
function unit_decimal_label(format::UnitTickFormat, multiple::Float64, significant_digits::Int,
    step_multiple::Union{Real,Nothing}, max_leading_zeros::Int)::String
    digits = significant_digits
    if step_multiple !== nothing && step_multiple > 0
        digits = max(digits, floor(Int, log10(abs(multiple))) + 1 + step_decimals(Float64(step_multiple)))
    end
    return string(format_numeric_tick_label(multiple, clamp(digits, 1, 15); max_leading_zeros=max_leading_zeros),
        format.symbol)
end

"""
    axis_tick_labels(format, ticks, significant_digits; offset=0.0) -> Vector{String}

Every label of one axis, formatted together rather than one at a time — which is what lets a format
keep an axis internally consistent. [`tick_label`](@ref) is the same thing for a single value.
"""
function axis_tick_labels(format::AbstractTickFormat, ticks::Vector{Float32}, significant_digits::Int;
    offset::Float64=0.0)::Vector{String}
    # Two calls, not `step=…` that may be `nothing`: such a keyword is a call dispatched at run time.
    length(ticks) >= 2 || return String[tick_label(format, Float64(tick) - offset, significant_digits) for tick in ticks]
    step = Float64(ticks[2]) - Float64(ticks[1])
    return String[tick_label(format, Float64(tick) - offset, significant_digits; step=step) for tick in ticks]
end

tick_label(format::NegatedTickFormat, value::Real, significant_digits::Int;
    step::Union{Real,Nothing}=nothing, max_leading_zeros::Int=1)::String =
    step === nothing ?
    tick_label(format.inner, negated_tick_value(value), significant_digits; max_leading_zeros=max_leading_zeros) :
    tick_label(format.inner, negated_tick_value(value), significant_digits; step=abs(step), max_leading_zeros=max_leading_zeros)

# Labelled together by the inner format, in its own ascending order, so it keeps its axis consistent.
function axis_tick_labels(format::NegatedTickFormat, ticks::Vector{Float32}, significant_digits::Int;
    offset::Float64=0.0)::Vector{String}
    values = reverse!(Float32[negated_tick_value(tick) for tick in ticks])
    return reverse!(axis_tick_labels(format.inner, values, significant_digits; offset=negated_tick_value(offset)))
end

"""
A unit axis is written all one way: the moment one tick needs decimals, every tick gets them. An
axis reading `0.4875π, π/2, 0.5125π` states the same quantity two ways one tick apart and reads as
a mistake, however correct each label is on its own.
"""
function axis_tick_labels(format::UnitTickFormat, ticks::Vector{Float32}, significant_digits::Int;
    offset::Float64=0.0)::Vector{String}
    (isfinite(format.unit) && format.unit > 0) || return invoke(axis_tick_labels,
        Tuple{AbstractTickFormat,Vector{Float32},Int}, format, ticks, significant_digits; offset=offset)

    step = length(ticks) >= 2 ? Float64(ticks[2]) - Float64(ticks[1]) : nothing
    step_multiple = step === nothing ? nothing : abs(step) / format.unit
    multiples = Float64[(Float64(tick) - offset) / format.unit for tick in ticks]

    zero_tolerance = unit_zero_tolerance(step_multiple)
    fractional = all(multiple -> abs(multiple) <= zero_tolerance ||
        unit_fraction_of(format, multiple, step_multiple) !== nothing, multiples)

    return String[
        if abs(multiple) <= zero_tolerance
            "0"
        elseif fractional
            unit_fraction_label(unit_fraction_of(format, multiple, step_multiple), format.symbol)
        else
            unit_decimal_label(format, multiple, significant_digits, step_multiple, 1)
        end
        for multiple in multiples
    ]
end

"""
Write `fraction` of a unit called `symbol` the way it is read aloud: `π`, `-π`, `3π`, `π/2`,
`-3π/4`. The coefficient `1` is left off — `π/2`, never `1π/2`.
"""
function unit_fraction_label(fraction::Rational, symbol::AbstractString)::String
    num = numerator(fraction)
    den = denominator(fraction)
    sign_text = num < 0 ? "-" : ""
    magnitude = abs(num)
    coefficient = magnitude == 1 ? symbol : string(magnitude, symbol)
    return den == 1 ? string(sign_text, coefficient) : string(sign_text, coefficient, "/", den)
end

# ── Logarithmic axes ─────────────────────────────────────────────────────────

"""
    LogTickFormat()

An axis read in decades: the data is plotted as `log10` of its values, and every tick is placed and
labelled as the value it stands for — `10⁻³`, `10⁻²`, … on the decades, with the eight values between
two decades (`2×10⁻³ … 9×10⁻³`) as light minor grid lines ([`minor_tick_positions`](@ref)). A bit error
rate falling from `10⁻¹` to `10⁻⁶` is the case it was made for: on a linear axis everything below the
first decade is a flat line on zero.

As with [`NegatedTickFormat`](@ref), only the axis knows: the caller plots `log10.(values)` (leaving out
what is not positive, which has no place on it), and the plot's range, zoom and pan are all in those
logarithms. Wrapped in a `NegatedTickFormat`, the axis also grows the other way.
"""
LogTickFormat

"""
    minor_tick_positions(format, min_val, max_val, approx_num_ticks) -> Vector{Float32}

Positions for grid lines finer than the ticks, unlabelled — none for an axis that has no such idea. A
decade axis has them between its decades (see [`LogTickFormat`](@ref)).
"""
minor_tick_positions(::AbstractTickFormat, ::Float32, ::Float32, ::Int)::Vector{Float32} = Float32[]

minor_tick_positions(format::NegatedTickFormat, min_val::Float32, max_val::Float32, approx_num_ticks::Int)::Vector{Float32} =
    reverse!(Float32[negated_tick_value(tick) for tick in
        minor_tick_positions(format.inner, negated_tick_value(max_val), negated_tick_value(min_val), approx_num_ticks)])

"""
The fewest decades a range must span to be ticked on decades alone; a shorter one is ticked on values
between them too, or it would show one tick or none.
"""
const LOG_TICK_MIN_DECADES = 1.5

"""
The most decades whose in-between values are drawn as minor grid lines: past it the eight lines a
decade crowd into a grey band.
"""
const LOG_MINOR_MAX_DECADES = 12

"""
The step, in whole decades, between the major ticks of a log axis spanning `span` decades, roughly
`approx_num_ticks` of them: 1, 2, 5, 10, 20, …
"""
function log_decade_step(span::Float64, approx_num_ticks::Int)::Int
    raw = span / max(approx_num_ticks, 1)
    raw <= 1.0 && return 1
    magnitude = exp10(floor(log10(raw)))
    for nice in (1.0, 2.0, 5.0, 10.0)
        nice * magnitude >= raw && return round(Int, nice * magnitude)
    end
    return round(Int, 10.0 * magnitude)
end

function tick_positions(::LogTickFormat, min_val::Float32, max_val::Float32, approx_num_ticks::Int)::Vector{Float32}
    min_val >= max_val && return Float32[]
    low, high = Float64(min_val), Float64(max_val)
    (isfinite(low) && isfinite(high)) || return Float32[]
    slack = 1e-6

    if high - low >= LOG_TICK_MIN_DECADES
        step = log_decade_step(high - low, approx_num_ticks)
        first_decade = ceil(Int, (low - slack) / step) * step
        return Float32[Float32(decade) for decade in first_decade:step:floor(Int, high+slack)]
    end

    # Less than two decades in view: the values between the decades as well — 1, 2 and 5 of each, or
    # every digit — and on a range narrower still, a plain decimal grid of the values themselves.
    for mantissas in ((1, 2, 5), 1:9)
        ticks = Float32[]
        for decade in floor(Int, low):ceil(Int, high), mantissa in mantissas
            position = decade + log10(mantissa)
            low - slack <= position <= high + slack && push!(ticks, Float32(position))
        end
        length(ticks) >= 3 && return sort!(ticks)
    end
    values = tick_positions(NUMERIC_TICKS, Float32(exp10(low)), Float32(exp10(high)), approx_num_ticks)
    return Float32[Float32(log10(value)) for value in values if value > 0]
end

function minor_tick_positions(::LogTickFormat, min_val::Float32, max_val::Float32, ::Int)::Vector{Float32}
    low, high = Float64(min_val), Float64(max_val)
    (isfinite(low) && isfinite(high) && LOG_TICK_MIN_DECADES <= high - low <= LOG_MINOR_MAX_DECADES) ||
        return Float32[]
    minors = Float32[]
    for decade in floor(Int, low):ceil(Int, high), mantissa in 2:9
        position = decade + log10(mantissa)
        low <= position <= high && push!(minors, Float32(position))
    end
    return minors
end

"""
A decade is written as a power of ten, `10⁻³`; a value between decades as its digits times one,
`2×10⁻³` (`2.5×10⁻³` on a finer grid), or in plain digits near 1, where `2` reads better than `2×10⁰`.
"""
function tick_label(::LogTickFormat, value::Real, significant_digits::Int;
    step::Union{Real,Nothing}=nothing, max_leading_zeros::Int=1)::String
    v = Float64(value)
    isfinite(v) || return string(v)
    decade = round(Int, v)
    abs(v - decade) < 1e-4 && return string("10", superscript_exponent(decade))
    exponent = floor(Int, v + 1e-9)
    0 <= exponent <= 1 && return log_tick_digits(exp10(v), significant_digits)
    return string(log_tick_digits(exp10(v - exponent), significant_digits), "×10", superscript_exponent(exponent))
end

"""`value` in the fewest digits that write it to `significant_digits`: `2`, `2.5`, never `2.0`."""
function log_tick_digits(value::Float64, significant_digits::Int)::String
    rounded = round(value; sigdigits=max(significant_digits, 2))
    return isinteger(rounded) ? string(Int(rounded)) : string(rounded)
end
