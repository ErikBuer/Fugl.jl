using Fugl

function test_dropdown()
    long_options = [
        "Option $i — a label far too long to fit in a narrow dropdown" for i in 1:20
    ]
    push!(long_options, "Short")

    clipped_state = Ref(DropdownState(long_options; selected_index=1))
    widened_state = Ref(DropdownState(long_options; selected_index=1))
    narrow_state = Ref(DropdownState(long_options; selected_index=1))

    clipped_style = DropdownStyle(list_fits_options=false)
    widened_style = DropdownStyle(max_label_characters=14)
    narrow_style = DropdownStyle(max_label_characters=14, list_fits_options=false)

    selected_label(state) = state.selected_index > 0 ? state.options[state.selected_index] : "None"

    column_width = 150.0f0

    function MyApp()
        IntrinsicColumn([
            IntrinsicHeight(Container(Fugl.TextLabel("Clipped · culled, list widened · culled, list narrow"))),
            IntrinsicHeight(IntrinsicRow([
                FixedWidth(
                    Dropdown(
                        clipped_state[];
                        style=clipped_style,
                        on_state_change=(new_state) -> clipped_state[] = new_state,
                        on_select=(value, index) -> println("Clipped: $value (index: $index)")
                    ),
                    column_width),
                FixedWidth(
                    Dropdown(
                        widened_state[];
                        style=widened_style,
                        on_state_change=(new_state) -> widened_state[] = new_state,
                        on_select=(value, index) -> println("Widened: $value (index: $index)")
                    ),
                    column_width),
                FixedWidth(
                    Dropdown(
                        narrow_state[];
                        style=narrow_style,
                        on_state_change=(new_state) -> narrow_state[] = new_state,
                        on_select=(value, index) -> println("Narrow: $value (index: $index)")
                    ),
                    column_width),
                Fugl.Empty(),
            ], spacing=10.0f0)),
            IntrinsicHeight(Container(Fugl.TextLabel("Clipped: $(selected_label(clipped_state[]))"))),
            IntrinsicHeight(Container(Fugl.TextLabel("Widened: $(selected_label(widened_state[]))"))),
            IntrinsicHeight(Container(Fugl.TextLabel("Narrow: $(selected_label(narrow_state[]))"))),
            Fugl.Empty(),
        ], spacing=0.0)
    end

    Fugl.run(MyApp, title="Dropdown Test", window_width_points=720, window_height_points=360, fps_overlay=true)
end

test_dropdown()
