"""
    TextField(
        state::EditorState=EditorState();
        max_length::Union{Int, Nothing}=nothing,
        style::TextEditorStyle=TextBoxStyle(border_width=1.0f0),
        invalid_style::Union{TextEditorStyle, Nothing}=nothing,
        is_valid::Union{Function, Nothing}=nothing,
        on_state_change=(new_state::EditorState) -> nothing,
        on_change=(new_text) -> nothing,
        on_focus=() -> nothing,
        on_blur=() -> nothing,
        completion=nothing,
        completion_style=CompletionMenuStyle(),
        spelling=nothing
    )

Single-line form field for entering text. Supports optional length limiting.

## Arguments
- `state::EditorState`: Initial state of the text box.
- `max_length::Union{Int, Nothing}`: Maximum number of characters allowed (default is `nothing` for unlimited).
- `style::TextEditorStyle`: Style for the text field.
- `invalid_style::Union{TextEditorStyle, Nothing}`: Style drawn instead of `style` while `is_valid` rejects the text.
- `is_valid::Union{Function, Nothing}`: Takes the text as it stands, typed or committed, and returns whether it is a legal value.
- `on_state_change::Function`: Callback for when the state changes. Must update a state ref or similar.
- `on_change::Function`: Optional callback for when the text changes. Passes the new text string.
- `on_focus::Function`: Optional callback for when the component gains focus.
- `on_blur::Function`: Optional callback for when the component loses focus.
- `completion`: What the menu at the caret offers (a `CompletionSource`, e.g. `LatexCompletion()`), or `nothing`.
- `completion_style::CompletionMenuStyle`: How that menu is drawn.
- `spelling`: A `SpellChecker` whose misspelled words are underlined and corrected, or `nothing`.
"""
function TextField(
    state::EditorState=EditorState();
    max_length::Union{Int,Nothing}=nothing,
    style::TextEditorStyle=TextBoxStyle(border_width=1.0f0),
    invalid_style::Union{TextEditorStyle,Nothing}=nothing,
    is_valid::Union{Function,Nothing}=nothing,
    on_state_change::F1=(new_state::EditorState) -> nothing,
    on_change::F2=(new_text) -> nothing,
    on_focus::F3=() -> nothing,
    on_blur::F4=() -> nothing,
    completion::Union{Nothing,CompletionSource}=nothing,
    completion_style::CompletionMenuStyle=CompletionMenuStyle(),
    spelling::Union{Nothing,SpellChecker}=nothing
) where {F1,F2,F3,F4}  # `F1`, `F2`, `F3`, `F4`: an argument only passed on is compiled for `Function` otherwise
    # The text as it stands, typed or committed, judged every frame: an illegal value is drawn in
    # `invalid_style` (a red border, say) until it is corrected or committed. Judged here, where
    # `is_valid` is called, so this method is compiled for its type.
    if invalid_style !== nothing && is_valid !== nothing && !is_valid(state.text)
        style = invalid_style
    end
    # Wrapped here, so the body below is compiled once rather than once per closure type.
    return text_field(state, max_length, style,
        wrap_callback(StateCallback{EditorState}, on_state_change),
        wrap_callback(Callback{Nothing,Tuple{String}}, on_change),
        wrap_callback(VoidCallback, on_focus),
        wrap_callback(VoidCallback, on_blur),
        completion, completion_style, spelling)
end

function text_field(state::EditorState, max_length::Union{Int,Nothing}, style::TextEditorStyle,
    on_state_change::StateCallback{EditorState}, on_change::Callback{Nothing,Tuple{String}},
    on_focus::VoidCallback, on_blur::VoidCallback,
    completion::Union{Nothing,CompletionSource}, completion_style::CompletionMenuStyle,
    spelling::Union{Nothing,SpellChecker})
    height = control_height(style)

    return (
        FixedHeight(
        TextBox(
            state,
            style=style,
            on_focus=on_focus,
            on_blur=on_blur,
            completion=completion,
            completion_style=completion_style,
            spelling=spelling,
            on_state_change=(new_state) -> begin
                text = new_state.text

                # Remove newlines to keep it single-line
                text = replace(text, '\n' => "")
                text = replace(text, '\r' => "")

                # Apply length limit if specified
                if max_length !== nothing && length(text) > max_length
                    text = text[1:max_length]
                end

                # Create cleaned state
                cleaned_state = EditorState(new_state; text=text)

                # Check if this is a focus loss (was focused, now not focused)
                focus_lost = state.is_focused && !new_state.is_focused

                # Call on_change only on focus loss to avoid disrupting typing
                if focus_lost
                    on_state_change(cleaned_state)
                    on_change(text)
                else
                    # Just update state without triggering on_change
                    on_state_change(cleaned_state)
                end
            end,
            on_change=(new_text) -> begin
                # Handle Enter key press by removing newlines and applying length limit
                if occursin('\n', new_text)
                    clean_text = replace(new_text, '\n' => "")
                    clean_text = replace(clean_text, '\r' => "")

                    # Apply length limit if specified
                    if max_length !== nothing && length(clean_text) > max_length
                        clean_text = clean_text[1:max_length]
                    end

                    # Update state and trigger change callback on Enter
                    temp_state = EditorState(clean_text)
                    on_state_change(temp_state)
                    on_change(clean_text)
                end
                # Note: We don't call on_change for regular text changes during typing
                # to avoid focus disruption. on_change is only called on focus loss or Enter.
            end,
            cache_rendering=false
        ), height)
    )
end