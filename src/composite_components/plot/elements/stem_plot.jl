struct StemPlotElement <: AbstractPlotElement
    x_data::Vector{Float32}
    y_data::Vector{Float32}
    line_color::Vec4{Float32}
    fill_color::Vec4{Float32}
    border_color::Vec4{Float32}
    line_width::Float32
    marker_size::Float32
    border_width::Float32
    marker_type::MarkerType
    line_cap::LineCap
    baseline::Float32  # Y value for stem baseline
    label::String
    muted::Bool
    hovered::Bool
end

function StemPlotElement(
    y_data::Vector{<:Real};
    x_data::Union{Vector{<:Real},Nothing}=nothing,
    line_color::Vec4{Float32}=Vec4{Float32}(0.28f0, 0.4f0, 0.74f0, 1.0f0),
    fill_color::Vec4{Float32}=Vec4{Float32}(0.28f0, 0.4f0, 0.74f0, 1.0f0),
    border_color::Vec4{Float32}=Vec4{Float32}(0.28f0, 0.4f0, 0.74f0, 1.0f0),
    line_width::Float32=2.5f0,
    marker_size::Float32=5.0f0,
    border_width::Float32=0.0f0,
    marker_type::MarkerType=CIRCLE,
    line_cap::LineCap=ROUND_CAP,
    baseline::Float32=0.0f0,
    label::String="",
    muted::Bool=false,
    hovered::Bool=false
)
    y_f32 = float32_data(y_data)
    x_f32 = x_data === nothing ? Float32.(1:length(y_data)) : float32_data(x_data)
    return StemPlotElement(x_f32, y_f32, line_color, fill_color, border_color, line_width, marker_size, border_width, marker_type, line_cap, baseline, label, muted, hovered)
end

marker_overhang(element::StemPlotElement)::Float32 = element.marker_size + element.border_width

"""
Create a new StemPlotElement from an existing element with keyword-based modifications.
"""
function StemPlotElement(elem::StemPlotElement;
    x_data=elem.x_data,
    y_data=elem.y_data,
    line_color=elem.line_color,
    fill_color=elem.fill_color,
    border_color=elem.border_color,
    line_width=elem.line_width,
    marker_size=elem.marker_size,
    border_width=elem.border_width,
    marker_type=elem.marker_type,
    line_cap=elem.line_cap,
    baseline=elem.baseline,
    label=elem.label,
    muted=elem.muted,
    hovered=elem.hovered
)
    return StemPlotElement(x_data, y_data, line_color, fill_color, border_color, line_width, marker_size, border_width, marker_type, line_cap, baseline, label, muted, hovered)
end

"""
Toggle the muted state of a StemPlotElement.
"""
toggle_mute(elem::StemPlotElement) = StemPlotElement(elem; muted=!elem.muted)

"""
Toggle the hovered state of a StemPlotElement.
"""
toggle_hover(elem::StemPlotElement) = StemPlotElement(elem; hovered=!elem.hovered)