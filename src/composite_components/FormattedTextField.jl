"""
    FormattedTextField(
        state::EditorState=EditorState();
        max_length::Union{Int, Nothing}=nothing,
        parser::Union{Function, Nothing}=nothing,
        validator::Union{Function, Nothing}=nothing,
        style::TextEditorStyle=TextBoxStyle(border_width=1.0f0),
        invalid_style::Union{TextEditorStyle, Nothing}=nothing,
        is_valid::Union{Function, Nothing}=nothing,
        on_state_change=(new_state::EditorState) -> nothing,
        on_change=(parsed_value) -> nothing,
        on_focus=() -> nothing,
        on_blur=() -> nothing
    )

Single-line form field with custom formatting, validation, and parsing.

## Arguments
- `state::EditorState`: Initial state of the text box.
- `max_length::Union{Int, Nothing}`: Maximum number of characters allowed (default is `nothing` for unlimited).
- `parser::Union{Function, Nothing}`: Function that takes text and returns `(cleaned_text::String, parsed_value)`. Applied on focus loss and Enter.
- `validator::Union{Function, Nothing}`: Function that filters input during typing. Takes text, returns filtered text.
- `style::TextEditorStyle`: Style for the text field.
- `invalid_style::Union{TextEditorStyle, Nothing}`: Style drawn instead of `style` while `is_valid` rejects the text.
- `is_valid::Union{Function, Nothing}`: Takes the text as it stands, typed or committed, and returns whether it is a legal value.
- `on_state_change::Function`: Callback for when the state changes. Must update a state ref or similar.
- `on_change::Function`: Optional callback for when parsing succeeds. Receives the parsed value.
- `on_focus::Function`: Optional callback for when the component gains focus.
- `on_blur::Function`: Optional callback for when the component loses focus.

## Example: Hex Color Field
```julia
hex_parser(text) = begin
    # Remove # prefix if present, ensure uppercase
    clean = uppercase(replace(text, "#" => ""))
    # Validate hex format
    if match(r"^[0-9A-F]{6}\$", clean) !== nothing
        return ("#" * clean, clean)
    else
        return ("#000000", "000000")  # Default to black
    end
end

hex_validator(text) = begin
    # Allow only valid hex characters and #
    replace(uppercase(text), r"[^#0-9A-F]" => "")
end

FormattedTextField(
    state,
    parser=hex_parser,
    validator=hex_validator,
    on_change=(hex_value) -> println("Valid hex: ", hex_value)
)
```
"""
function FormattedTextField(
    state::EditorState=EditorState();
    max_length::Union{Int,Nothing}=nothing,
    parser::P=nothing,
    validator::V=nothing,
    style::TextEditorStyle=TextBoxStyle(border_width=1.0f0),
    invalid_style::Union{TextEditorStyle,Nothing}=nothing,
    is_valid::Union{Function,Nothing}=nothing,
    on_state_change::F1=(new_state::EditorState) -> nothing,
    on_change::F2=(parsed_value) -> nothing,
    on_focus::F3=() -> nothing,
    on_blur::F4=() -> nothing
) where {P<:Union{Function,Nothing},V<:Union{Function,Nothing},F1,F2,F3,F4}  # `P`, `V`, `F1`, `F2`, `F3`, `F4`: an argument only passed on is compiled for `Function` otherwise
    # The text as it stands, typed or committed, judged every frame: an illegal value is drawn in
    # `invalid_style` (a red border, say) until it is corrected or committed. Judged here, where
    # `is_valid` is called, so this method is compiled for its type.
    if invalid_style !== nothing && is_valid !== nothing && !is_valid(state.text)
        style = invalid_style
    end
    # The callbacks are wrapped here, so the body below is not compiled again for each of their
    # closure types. Not `on_change`: what it is handed is the parser's, of a type only the parser
    # knows, and a `Callback{Nothing,Tuple{Any}}` of it does not trim.
    return formatted_text_field(state, max_length, parser, validator, style,
        wrap_callback(StateCallback{EditorState}, on_state_change),
        on_change,
        wrap_callback(VoidCallback, on_focus),
        wrap_callback(VoidCallback, on_blur))
end

function formatted_text_field(state::EditorState, max_length::Union{Int,Nothing},
    parser::P, validator::V, style::TextEditorStyle,
    on_state_change::StateCallback{EditorState}, on_change::C,
    on_focus::VoidCallback, on_blur::VoidCallback) where {P<:Union{Function,Nothing},V<:Union{Function,Nothing},C}
    height = control_height(style)

    return (
        FixedHeight(
        TextBox(
            state,
            style=style,
            on_focus=on_focus,
            on_blur=on_blur,
            on_state_change=(new_state) -> begin
                text = new_state.text

                # Remove newlines to keep it single-line
                text = replace(text, '\n' => "")
                text = replace(text, '\r' => "")

                # Apply validator during typing if provided
                if validator !== nothing
                    text = validator(text)
                end

                # Apply length limit if specified
                if max_length !== nothing && length(text) > max_length
                    text = text[1:max_length]
                end

                # Create cleaned state
                cleaned_state = EditorState(new_state; text=text)

                # Check if this is a focus loss (was focused, now not focused)
                focus_lost = state.is_focused && !new_state.is_focused

                # Apply parser on focus loss
                if focus_lost && parser !== nothing
                    try
                        (parsed_text, parsed_value) = parser(text)
                        final_state = EditorState(cleaned_state; text=parsed_text)
                        on_state_change(final_state)
                        on_change(parsed_value)
                    catch e
                        # Parser failed, just update state without calling on_change
                        on_state_change(cleaned_state)
                    end
                else
                    # Just update state without parsing
                    on_state_change(cleaned_state)
                end
            end,
            on_change=(new_text) -> begin
                # Handle Enter key press
                if occursin('\n', new_text)
                    clean_text = replace(new_text, '\n' => "")
                    clean_text = replace(clean_text, '\r' => "")

                    # Apply validator if provided
                    if validator !== nothing
                        clean_text = validator(clean_text)
                    end

                    # Apply length limit if specified
                    if max_length !== nothing && length(clean_text) > max_length
                        clean_text = clean_text[1:max_length]
                    end

                    # Apply parser on Enter if provided
                    if parser !== nothing
                        try
                            (parsed_text, parsed_value) = parser(clean_text)
                            final_state = EditorState(parsed_text)
                            on_state_change(final_state)
                            on_change(parsed_value)
                        catch e
                            # Parser failed, use cleaned text
                            temp_state = EditorState(clean_text)
                            on_state_change(temp_state)
                        end
                    else
                        # No parser, just use cleaned text
                        temp_state = EditorState(clean_text)
                        on_state_change(temp_state)
                        on_change(clean_text)
                    end
                end
            end,
            cache_rendering=false
        ), height)
    )
end