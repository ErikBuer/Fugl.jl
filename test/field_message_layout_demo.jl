using Fugl

const LABEL_WIDTH = 110.0f0
const ERROR_COLOR = Vec4f(0.85, 0.2, 0.2, 1.0)
const WARNING_COLOR = Vec4f(0.85, 0.6, 0.0, 1.0)

field_style = TextBoxStyle(border_width=1.0f0)
error_field_style = TextBoxStyle(border_width=1.0f0, border_color=ERROR_COLOR)
warning_field_style = TextBoxStyle(border_width=1.0f0, border_color=WARNING_COLOR)
error_text_style = TextStyle(size_points=12, color=ERROR_COLOR)
warning_text_style = TextStyle(size_points=12, color=WARNING_COLOR)

dialog_state = Ref(DialogState())
host_state = Ref(EditorState("example.local"))
port_state = Ref(EditorState("80a"))
timeout_state = Ref(EditorState("2"))
retries_state = Ref(EditorState("3"))

port_valid(text) = (port = tryparse(Int, strip(text)); port !== nothing && 1 <= port <= 65535)

field(state, style; is_valid=nothing) = FormattedTextField(state[];
    style=style, invalid_style=error_field_style, is_valid=is_valid,
    on_state_change=(new_state) -> state[] = new_state)

message(text, style) = TextLabel(text; style=style, horizontal_align=:left)

label(text) = FixedWidth(TextLabel(text; horizontal_align=:left, vertical_align=:top), LABEL_WIDTH)

# The message under the field only, beside the label: the flexible half of the row holds it.
field_row(name, control, ::Nothing) = IntrinsicHeight(IntrinsicRow(AbstractView[
    label(name), FlexibleWidth(control)]; spacing=8.0f0))
field_row(name, control, note) = IntrinsicHeight(IntrinsicRow(AbstractView[
    label(name),
    FlexibleWidth(IntrinsicColumn(AbstractView[control, note]; spacing=3.0f0)),
]; spacing=8.0f0))

function settings()
    port_text = port_state[].text
    port_message = port_valid(port_text) ? nothing :
                   message("A whole number from 1 to 65535: \"$(port_text)\" is not a port.", error_text_style)
    rows = AbstractView[
        field_row("Host", field(host_state, field_style), nothing),
        field_row("Port", field(port_state, field_style; is_valid=port_valid), port_message),
        field_row("Timeout [s]", field(timeout_state, warning_field_style),
            message("The value is accepted, but a timeout this short may give up on a slow network " *
                "before the other end has had a chance to answer.", warning_text_style)),
        field_row("Retries", field(retries_state, field_style), nothing),
        IntrinsicHeight(Row(AbstractView[
            FlexibleWidth(TextLabel("Two thirds of the row: this text wraps at the width it is drawn at, " *
                "not at half the row."; horizontal_align=:left); weight=2.0),
            FlexibleWidth(message("One third, a warning that wraps over several lines.", warning_text_style)),
        ]; spacing=8.0f0)),
    ]
    return IntrinsicColumn(rows; spacing=10.0f0)
end

function MyApp()
    background = Container(TextLabel("Drag the dialog's sides to make it narrower"))
    return Dialog(
        background,
        Container(settings()),
        title="Connection (mock-up)",
        child_width=420.0f0,
        child_height=560.0f0,
        state=dialog_state[],
        style=DialogStyle(frame=ContainerStyle(background_color=Vec4f(0.95, 0.95, 0.95, 1.0),
            padding=10.0f0, corner_radius=8.0f0)),
        on_state_change=(new_state) -> dialog_state[] = new_state,
        on_close=() -> dialog_state[] = dialog_at_default_size(dialog_state[])
    )
end

Fugl.run(MyApp, title="Field Message Layout Demo", window_width_points=900, window_height_points=700)
