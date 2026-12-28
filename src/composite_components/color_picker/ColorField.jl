include("color_field_state.jl")
include("color_field_style.jl")

"""
    ColorFieldView <: SizedView

The usual form control for a color: a small swatch showing the current color, optionally
followed by an editable hex field, with a `ColorPicker` that opens in a floating panel
when the swatch is clicked.

The panel renders through the overlay system (like `Popover`), so it draws above
everything else and is hit-tested unclipped — a color field inside a scroll area or a narrow
sidebar still gets a full-size picker. Clicking anywhere outside the panel closes it.

The hex field and the picker are two views of one value: picking a color rewrites the hex text,
and committing hex text (on Enter/blur) moves the picker. Unparseable hex is ignored rather than
rejected loudly, so a half-typed `#1A` does nothing until it becomes a color.
"""
struct ColorFieldView <: SizedView
    state::ColorFieldState
    hex_field::AnyView              # `nothing`-free: an `Empty()` when `show_hex` is off
    show_hex::Bool
    style::ColorFieldStyle
    picker_style::ColorPickerStyle
    on_state_change::StateCallback{ColorFieldState}
    on_change::Callback{Nothing,Tuple{Vec4{Float32}}}
end

"""
    ColorField(state; show_hex=true, style, picker_style, on_state_change, on_change)

Build a `ColorFieldView`. `on_state_change` must store the new state (it carries the
color, whether the panel is open, and the hex editor's own state); `on_change` reports just the
RGBA color whenever it changes.
"""
function ColorField(
    state::ColorFieldState=ColorFieldState();
    show_hex::Bool=true,
    style::ColorFieldStyle=ColorFieldStyle(),
    picker_style::ColorPickerStyle=ColorPickerStyle(),
    on_state_change::F1=(new_state) -> nothing,
    on_change::F2=(new_color) -> nothing
)::ColorFieldView where {F1,F2}  # `F1`, `F2`: an argument only passed on is compiled for `Function` otherwise
    # Wrapped here, so the body below is compiled once rather than once per closure type.
    return color_field(state, show_hex, style, picker_style,
        wrap_callback(StateCallback{ColorFieldState}, on_state_change),
        wrap_callback(Callback{Nothing,Tuple{Vec4{Float32}}}, on_change))
end

function color_field(state::ColorFieldState, show_hex::Bool, style::ColorFieldStyle,
    picker_style::ColorPickerStyle, wrapped_state_change::StateCallback{ColorFieldState},
    wrapped_change::Callback{Nothing,Tuple{Vec4{Float32}}})::ColorFieldView

    hex_field = if show_hex
        TextField(
            state.hex_editor;
            style=style.hex_style,
            on_state_change=(new_editor) -> wrapped_state_change(ColorFieldState(state; hex_editor=new_editor)),
            on_change=(text) -> begin
                parsed = color_from_hex(text)
                parsed === nothing && return
                # Only an 8-digit "#RRGGBBAA" carries alpha; for the shorter forms keep the alpha
                # the picker already holds, so typing "#RRGGBB" into a translucent color doesn't
                # silently make it opaque.
                digits = lstrip(strip(text), '#')
                color = length(digits) == 8 ? parsed :
                        Vec4{Float32}(parsed[1], parsed[2], parsed[3], state.picker.alpha)
                picker = ColorPickerState(color)
                wrapped_state_change(ColorFieldState(state; picker=picker, hex_editor=EditorState(color_to_hex(color))))
                wrapped_change(color)
            end
        )
    else
        Empty()
    end

    return ColorFieldView(state, hex_field, show_hex, style, picker_style, wrapped_state_change, wrapped_change)
end

"""
The swatch is a fixed square; the hex field takes the rest of the width. Height follows the
swatch unless the hex field is taller.
"""
function measure(view::ColorFieldView)::Tuple{Float32,Float32}
    swatch = view.style.swatch_size
    view.show_hex || return (swatch, swatch)

    # A `TextField` measures as infinitely wide (it takes whatever it is given), which would make
    # the whole field infinite and useless to `IntrinsicWidth` — fall back to the configured
    # minimum in that case, and only honor a finite measurement.
    hex_width, hex_height = measure(view.hex_field)
    resolved_hex_width = isfinite(hex_width) ? max(hex_width, view.style.hex_min_width) : view.style.hex_min_width
    return (swatch + view.style.spacing + resolved_hex_width, max(swatch, hex_height))
end

measure_height(view::ColorFieldView, ::Float32)::Float32 = measure(view)[2]
measure_width(view::ColorFieldView, available_height::Float32)::Float32 = measure(view)[1]
preferred_width(::ColorFieldView)::Bool = false
preferred_height(::ColorFieldView)::Bool = true

"""
`(swatch, hex)` rectangles for the trigger row. The swatch is vertically centred so it lines up
with the hex field's text regardless of the field's padding.
"""
function color_field_layout(view::ColorFieldView, x::Float32, y::Float32, width::Float32, height::Float32)
    swatch_size = min(view.style.swatch_size, height)
    swatch = Rectangle(x, y + (height - swatch_size) / 2, swatch_size, swatch_size)

    hex_x = x + swatch_size + view.style.spacing
    hex = Rectangle(hex_x, y, max(0.0f0, x + width - hex_x), height)
    return (swatch, hex)
end

"""
Where the picker panel goes: directly under the swatch, pushed back inside the window if it
would fall off the right or bottom edge (in which case it flips above the field).
"""
function color_field_panel_position(view::ColorFieldView, swatch::Rectangle, window_size::Size)::Tuple{Float32,Float32}
    style = view.style
    panel_x = clamp(swatch.x, 0.0f0, max(0.0f0, window_size.width - style.panel_width))

    below_y = swatch.y + swatch.height + style.panel_gap
    panel_y = if below_y + style.panel_height <= window_size.height
        below_y
    else
        max(0.0f0, swatch.y - style.panel_gap - style.panel_height)
    end

    return (panel_x, panel_y)
end

"""
The picker shown inside the panel, wired so its changes flow back into the field's state (and
its hex text). Built on demand by both the render and the input pass, which must agree.
"""
function color_field_picker(view::ColorFieldView)::ColorPickerView
    state = view.state
    on_state_change = view.on_state_change
    on_change = view.on_change

    return ColorPicker(
        state.picker;
        style=view.picker_style,
        on_state_change=(new_picker) -> begin
            hex = EditorState(color_to_hex(current_color(new_picker)))
            on_state_change(ColorFieldState(state; picker=new_picker, hex_editor=hex))
        end,
        on_change=(color) -> on_change(color)
    )
end

function interpret_view(view::ColorFieldView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    swatch, hex = color_field_layout(view, x, y, width, height)
    style = view.style
    color = current_color(view.state.picker)

    draw_color_swatch(
        swatch.x, swatch.y, swatch.width, swatch.height, color,
        style.swatch_corner_radius, style.swatch_border_color, style.swatch_border_width,
        view.picker_style, projection_matrix
    )

    if view.show_hex && hex.width > 0
        interpret_view(view.hex_field, hex.x, hex.y, hex.width, hex.height, projection_matrix, cursor_position, window_size)
    end

    view.state.is_open || return nothing

    panel_x, panel_y = color_field_panel_position(view, swatch, window_size)
    panel_style = style
    picker = color_field_picker(view)

    add_overlay_function() do
        draw_rounded_rectangle(
            current_backend(),
            generate_rectangle_vertices(panel_x, panel_y, panel_style.panel_width, panel_style.panel_height),
            panel_style.panel_width, panel_style.panel_height,
            panel_style.panel_background_color, panel_style.panel_border_color,
            panel_style.panel_border_width, panel_style.panel_corner_radius,
            projection_matrix, panel_style.anti_aliasing_width
        )

        content_x = panel_x + panel_style.panel_padding
        content_y = panel_y + panel_style.panel_padding
        content_width = panel_style.panel_width - 2 * panel_style.panel_padding
        content_height = panel_style.panel_height - 2 * panel_style.panel_padding
        interpret_view(picker, content_x, content_y, content_width, content_height, projection_matrix, cursor_position, window_size)
    end

    return nothing
end

function detect_click(view::ColorFieldView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    swatch, hex = color_field_layout(view, x, y, width, height)
    mouse_x = Float32(input_state.x)
    mouse_y = Float32(input_state.y)
    style = view.style

    # The panel is drawn as an overlay, above everything — its hit-test has to win over whatever
    # it covers, hence the large z bump (same convention as `Popover`).
    panel_z = Int32(parent_z + 1000)

    if view.state.is_open
        window_size = Size(get_effective_window_size()...)
        panel_x, panel_y = color_field_panel_position(view, swatch, window_size)
        panel = Rectangle(panel_x, panel_y, style.panel_width, style.panel_height)

        content_x = panel_x + style.panel_padding
        content_y = panel_y + style.panel_padding
        content_width = style.panel_width - 2 * style.panel_padding
        content_height = style.panel_height - 2 * style.panel_padding

        picker_action = with_unclipped_input() do
            detect_click(color_field_picker(view), input_state, content_x, content_y, content_width, content_height, panel_z)
        end
        picker_action !== nothing && return picker_action

        # Clicking the swatch again closes; clicking anywhere else outside the panel closes too,
        # which is what makes the panel feel like a menu rather than a stuck window. A drag that
        # began inside the picker is exempt — releasing outside must not count as "clicked away".
        if input_state.was_clicked[LeftButton] && !inside_rectangle(panel, mouse_x, mouse_y) &&
           view.state.picker.dragging === :none
            closed_state = ColorFieldState(view.state; is_open=false)
            return ClickResult(panel_z, () -> view.on_state_change(closed_state))
        end

        # Swallow presses inside the panel that no control claimed, so they don't fall through
        # to whatever the panel is covering.
        if inside_rectangle(panel, mouse_x, mouse_y)
            return ClickResult(panel_z, () -> nothing)
        end
    elseif inside_rectangle(swatch, mouse_x, mouse_y) && input_state.was_clicked[LeftButton]
        opened_state = ColorFieldState(view.state; is_open=true)
        return ClickResult(Int32(parent_z + 1), () -> view.on_state_change(opened_state))
    end

    if view.show_hex && hex.width > 0
        return detect_click(view.hex_field, input_state, hex.x, hex.y, hex.width, hex.height, parent_z)
    end

    return nothing
end
