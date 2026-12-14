"""
HSV ⇄ RGB conversion and hex parsing/formatting, used by the color picker but useful on their
own — a picker edits hue/saturation/value because that is what a two-dimensional gradient plus a
hue strip navigates naturally, while everything else in Fugl speaks RGBA `Vec4`.

Hue is in degrees `[0, 360)`; saturation, value, and alpha are `[0, 1]`; RGB channels are
`[0, 1]`.
"""

"""
    hsv_to_rgb(hue, saturation, value) -> (r, g, b)

Convert HSV to RGB. `hue` is in degrees (wrapped into `[0, 360)`), the rest are `[0, 1]`; the
returned channels are `Float32` in `[0, 1]`.
"""
function hsv_to_rgb(hue::Real, saturation::Real, value::Real)::NTuple{3,Float32}
    h = Float32(mod(hue, 360.0))
    s = clamp(Float32(saturation), 0.0f0, 1.0f0)
    v = clamp(Float32(value), 0.0f0, 1.0f0)

    c = v * s                       # chroma
    sector = h / 60.0f0
    x = c * (1.0f0 - abs(mod(sector, 2.0f0) - 1.0f0))
    m = v - c

    r, g, b = if sector < 1.0f0
        (c, x, 0.0f0)
    elseif sector < 2.0f0
        (x, c, 0.0f0)
    elseif sector < 3.0f0
        (0.0f0, c, x)
    elseif sector < 4.0f0
        (0.0f0, x, c)
    elseif sector < 5.0f0
        (x, 0.0f0, c)
    else
        (c, 0.0f0, x)
    end

    return (r + m, g + m, b + m)
end

"""
    rgb_to_hsv(r, g, b) -> (hue, saturation, value)

Convert RGB (channels in `[0, 1]`) to HSV, with `hue` in degrees. Grey inputs have no defined
hue; `0` is returned for them, so round-tripping a grey through
`rgb_to_hsv`/`hsv_to_rgb` reproduces the color but not a previously-held hue — the picker keeps
its own hue in state for exactly this reason.
"""
function rgb_to_hsv(r::Real, g::Real, b::Real)::NTuple{3,Float32}
    rf = clamp(Float32(r), 0.0f0, 1.0f0)
    gf = clamp(Float32(g), 0.0f0, 1.0f0)
    bf = clamp(Float32(b), 0.0f0, 1.0f0)

    max_channel = max(rf, gf, bf)
    min_channel = min(rf, gf, bf)
    chroma = max_channel - min_channel

    hue = if chroma ≈ 0.0f0
        0.0f0
    elseif max_channel == rf
        60.0f0 * mod((gf - bf) / chroma, 6.0f0)
    elseif max_channel == gf
        60.0f0 * ((bf - rf) / chroma + 2.0f0)
    else
        60.0f0 * ((rf - gf) / chroma + 4.0f0)
    end

    saturation = max_channel ≈ 0.0f0 ? 0.0f0 : chroma / max_channel
    return (mod(hue, 360.0f0), saturation, max_channel)
end

"""
    color_from_hsv(hue, saturation, value, alpha=1.0) -> Vec4{Float32}

RGBA color for an HSV triple plus alpha.
"""
function color_from_hsv(hue::Real, saturation::Real, value::Real, alpha::Real=1.0)::Vec4{Float32}
    r, g, b = hsv_to_rgb(hue, saturation, value)
    return Vec4{Float32}(r, g, b, clamp(Float32(alpha), 0.0f0, 1.0f0))
end

"""
    hsv_from_color(color) -> (hue, saturation, value, alpha)
"""
function hsv_from_color(color::Vec4{Float32})::NTuple{4,Float32}
    h, s, v = rgb_to_hsv(color[1], color[2], color[3])
    return (h, s, v, color[4])
end

"""
    color_to_hex(color; include_alpha=false) -> String

Format an RGBA color as `"#RRGGBB"` (or `"#RRGGBBAA"` when `include_alpha`). Channels are
rounded to the nearest byte, so this is lossy for colors that did not come from a hex string.
"""
function color_to_hex(color::Vec4{Float32}; include_alpha::Bool=false)::String
    to_byte(channel) = round(UInt8, clamp(channel, 0.0f0, 1.0f0) * 255.0f0)
    hex = string("#",
        string(to_byte(color[1]), base=16, pad=2),
        string(to_byte(color[2]), base=16, pad=2),
        string(to_byte(color[3]), base=16, pad=2))
    include_alpha && (hex *= string(to_byte(color[4]), base=16, pad=2))
    return uppercase(hex)
end

"""
    color_from_hex(text) -> Union{Nothing,Vec4{Float32}}

Parse `"#RGB"`, `"#RRGGBB"` or `"#RRGGBBAA"` (the leading `#` optional, case-insensitive) into
an RGBA color. Returns `nothing` for anything else, so callers can leave a half-typed field
alone rather than throwing mid-keystroke.
"""
function color_from_hex(text::AbstractString)::Union{Nothing,Vec4{Float32}}
    cleaned = strip(text)
    startswith(cleaned, "#") && (cleaned = cleaned[2:end])
    all(c -> isdigit(c) || ('a' <= lowercase(c) <= 'f'), cleaned) || return nothing

    channel(hex_pair) = Float32(parse(Int, hex_pair, base=16)) / 255.0f0

    if length(cleaned) == 3
        # Short form: each digit is doubled ("#F80" == "#FF8800").
        expanded = join(c^2 for c in cleaned)
        return Vec4{Float32}(channel(expanded[1:2]), channel(expanded[3:4]), channel(expanded[5:6]), 1.0f0)
    elseif length(cleaned) == 6
        return Vec4{Float32}(channel(cleaned[1:2]), channel(cleaned[3:4]), channel(cleaned[5:6]), 1.0f0)
    elseif length(cleaned) == 8
        return Vec4{Float32}(channel(cleaned[1:2]), channel(cleaned[3:4]), channel(cleaned[5:6]), channel(cleaned[7:8]))
    end

    return nothing
end
