include("color_conversion.jl")
include("color_picker_state.jl")
include("color_picker_style.jl")
include("draw.jl")

"""
    ColorPickerView <: SizedView

A color picker: a saturation/value gradient field with a draggable ring marker, a hue strip
below it, and (optionally) an alpha strip. Click anywhere in a control to jump to that value, or
press and drag to sweep — a drag keeps following the pointer after it leaves the control, which
is what makes picking a corner color (fully saturated, fully bright) possible without pixel-hunting.

State lives in `ColorPickerState` and is threaded back through `on_state_change`, in the
usual Fugl style; `on_change` additionally reports just the resulting RGBA color for callers that
do not care about the HSV decomposition.

Use it inline for a permanently-visible picker, or via `ColorField` for the usual
"swatch next to a hex field, click to open" arrangement.
"""
struct ColorPickerView <: SizedView
    state::ColorPickerState
    style::ColorPickerStyle
    on_state_change::StateCallback{ColorPickerState}
    on_change::Callback{Nothing,Tuple{Vec4{Float32}}}
end

"""
    ColorPicker(state; style, on_state_change, on_change)

Build a `ColorPickerView`. `on_change` receives the new RGBA color whenever the
selection moves; `on_state_change` receives the full picker state (including which control is
being dragged) and must be stored for the picker to work at all.
"""
function ColorPicker(
    state::ColorPickerState=ColorPickerState();
    style::ColorPickerStyle=ColorPickerStyle(),
    on_state_change::F1=(new_state) -> nothing,
    on_change::F2=(new_color) -> nothing
)::ColorPickerView where {F1,F2}  # `F1`, `F2`: an argument only passed on is compiled for `Function` otherwise
    return ColorPickerView(
        state, style,
        wrap_callback(StateCallback{ColorPickerState}, on_state_change),
        wrap_callback(Callback{Nothing,Tuple{Vec4{Float32}}}, on_change)
    )
end

"""
The picker's natural size: wide enough for a usable gradient, tall enough for the field at its
minimum height plus the strips.
"""
function measure(view::ColorPickerView)::Tuple{Float32,Float32}
    strips = view.style.show_alpha ? 2 : 1
    height = view.style.min_field_height + strips * (view.style.strip_height + view.style.spacing)
    return (200.0f0, height)
end

measure_height(view::ColorPickerView, ::Float32)::Float32 = measure(view)[2]
measure_width(view::ColorPickerView, ::Float32)::Float32 = measure(view)[1]
preferred_width(::ColorPickerView)::Bool = false
preferred_height(::ColorPickerView)::Bool = true

"""
Rectangles for the three controls, as `(field, hue_strip, alpha_strip)`; `alpha_strip` is
`nothing` when `style.show_alpha` is off. The strips keep their configured height and the field
absorbs whatever is left, so the picker scales by growing its gradient.
"""
function color_picker_layout(view::ColorPickerView, x::Float32, y::Float32, width::Float32, height::Float32)
    style = view.style
    strips = style.show_alpha ? 2 : 1
    strips_height = strips * (style.strip_height + style.spacing)
    field_height = max(style.min_field_height, height - strips_height)

    field = Rectangle(x, y, width, field_height)
    hue_y = y + field_height + style.spacing
    hue = Rectangle(x, hue_y, width, style.strip_height)

    alpha = if style.show_alpha
        Rectangle(x, hue_y + style.strip_height + style.spacing, width, style.strip_height)
    else
        nothing
    end

    return (field, hue, alpha)
end

function interpret_view(view::ColorPickerView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    style = view.style
    state = view.state
    field, hue_strip, alpha_strip = color_picker_layout(view, x, y, width, height)

    # ── Saturation/value field ───────────────────────────────────────────────
    draw_saturation_value_field(field.x, field.y, field.width, field.height, state.hue, style, projection_matrix)
    draw_control_border(field.x, field.y, field.width, field.height, style, projection_matrix)

    # Saturation runs left→right, value bottom→top; screen y grows downward, hence `1 - value`.
    marker_x = field.x + state.saturation * field.width
    marker_y = field.y + (1.0f0 - state.value) * field.height
    draw_picker_marker(marker_x, marker_y, style, projection_matrix)

    # ── Hue strip ────────────────────────────────────────────────────────────
    draw_hue_strip(hue_strip.x, hue_strip.y, hue_strip.width, hue_strip.height, style, projection_matrix)
    draw_control_border(hue_strip.x, hue_strip.y, hue_strip.width, hue_strip.height, style, projection_matrix)
    draw_strip_handle(hue_strip.x + (state.hue / 360.0f0) * hue_strip.width, hue_strip.y, hue_strip.height, style, projection_matrix)

    # ── Alpha strip ──────────────────────────────────────────────────────────
    if alpha_strip !== nothing
        opaque_color = color_from_hsv(state.hue, state.saturation, state.value, 1.0f0)
        draw_alpha_strip(alpha_strip.x, alpha_strip.y, alpha_strip.width, alpha_strip.height, opaque_color, style, projection_matrix)
        draw_control_border(alpha_strip.x, alpha_strip.y, alpha_strip.width, alpha_strip.height, style, projection_matrix)
        draw_strip_handle(alpha_strip.x + state.alpha * alpha_strip.width, alpha_strip.y, alpha_strip.height, style, projection_matrix)
    end

    return nothing
end

"""
The state a pointer at `(mouse_x, mouse_y)` implies for whichever control is `target`
(`:field`, `:hue` or `:alpha`), clamped to that control's own rectangle.
"""
function color_picker_state_at(
    view::ColorPickerView, target::Symbol,
    field::Rectangle, hue_strip::Rectangle, alpha_strip::Union{Nothing,Rectangle},
    mouse_x::Float32, mouse_y::Float32
)::ColorPickerState
    if target === :field
        saturation = field.width > 0 ? clamp((mouse_x - field.x) / field.width, 0.0f0, 1.0f0) : 0.0f0
        value = field.height > 0 ? clamp(1.0f0 - (mouse_y - field.y) / field.height, 0.0f0, 1.0f0) : 0.0f0
        return ColorPickerState(view.state; saturation=saturation, value=value)
    elseif target === :hue
        fraction = hue_strip.width > 0 ? clamp((mouse_x - hue_strip.x) / hue_strip.width, 0.0f0, 1.0f0) : 0.0f0
        # 360° is the same hue as 0°; clamping to just under keeps the handle at the right edge
        # instead of snapping back to the left.
        return ColorPickerState(view.state; hue=min(fraction * 360.0f0, 359.999f0))
    elseif target === :alpha && alpha_strip !== nothing
        fraction = alpha_strip.width > 0 ? clamp((mouse_x - alpha_strip.x) / alpha_strip.width, 0.0f0, 1.0f0) : 0.0f0
        return ColorPickerState(view.state; alpha=fraction)
    end
    return view.state
end

inside_rectangle(rect::Rectangle, px::Real, py::Real)::Bool =
    px >= rect.x && px <= rect.x + rect.width && py >= rect.y && py <= rect.y + rect.height

function detect_click(view::ColorPickerView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    z = Int32(parent_z + 1)
    field, hue_strip, alpha_strip = color_picker_layout(view, x, y, width, height)

    mouse_x = Float32(input_state.x)
    mouse_y = Float32(input_state.y)
    is_pressed = input_state.button_state[LeftButton] == IsPressed

    # A drag belongs to whichever control it started on — `state.dragging` — so sweeping past
    # the edge of the gradient keeps updating it rather than jumping to the strip underneath.
    if view.state.dragging !== :none
        if !is_pressed
            released_state = ColorPickerState(view.state; dragging=:none)
            return ClickResult(z, () -> view.on_state_change(released_state))
        end

        dragged_state = color_picker_state_at(view, view.state.dragging, field, hue_strip, alpha_strip, mouse_x, mouse_y)
        dragged_state = ColorPickerState(dragged_state; dragging=view.state.dragging)
        dragged_state == view.state && return ClickResult(z, () -> nothing)

        return ClickResult(z, () -> begin
            view.on_state_change(dragged_state)
            view.on_change(current_color(dragged_state))
        end)
    end

    # Not dragging yet: a press inside a control both sets the value and starts a drag, so
    # click-to-set and press-and-sweep are the same gesture.
    target = if inside_rectangle(field, mouse_x, mouse_y)
        :field
    elseif inside_rectangle(hue_strip, mouse_x, mouse_y)
        :hue
    elseif alpha_strip !== nothing && inside_rectangle(alpha_strip, mouse_x, mouse_y)
        :alpha
    else
        :none
    end

    (target === :none || !is_pressed) && return nothing

    pressed_state = color_picker_state_at(view, target, field, hue_strip, alpha_strip, mouse_x, mouse_y)
    pressed_state = ColorPickerState(pressed_state; dragging=target)

    return ClickResult(z, () -> begin
        view.on_state_change(pressed_state)
        view.on_change(current_color(pressed_state))
    end)
end
