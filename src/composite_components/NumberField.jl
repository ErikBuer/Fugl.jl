# `::Type{T}`, not `::Type`: compiled for `Type`, `parse(type, text)` is a call left to run time.
function smart_parse(::Type{T}, text::String) where {T}
    if T <: Integer
        # For integers, truncate at decimal point
        decimal_pos = findfirst('.', text)
        if decimal_pos !== nothing
            text = text[1:decimal_pos-1]  # Remove everything from decimal point onwards
        end
        return parse(T, text)
    else
        # For floats, parse normally
        return parse(T, text)
    end
end

function create_number_parser(::Type{T}) where {T}
    # `T`, not the argument: a closure keeps a type it captures as a `DataType`, and the calls on it
    # are then left to run time.
    return function (text::String)
        try
            parsed_value = smart_parse(T, text)
            return (string(parsed_value), parsed_value)
        catch
            default_value = zero(T)
            return (string(default_value), default_value)
        end
    end
end

function create_number_validator(type::Type{T}) where {T}  # `T`: an argument only passed on is compiled for `Type` otherwise
    return function (text::String)
        # Replace comma with decimal point
        text = replace(text, ',' => '.')
        # Remove all non-numeric characters except for decimal point, sign, and scientific notation
        return replace(text, r"[^0-9\.\-e]" => "")
    end
end

"""
    NumberField(
        state::EditorState=EditorState(),
        type::Type=Float64;
        style::TextEditorStyle=TextBoxStyle(border_width=1.0f0),
        on_state_change=(new_state::EditorState) -> nothing,
        on_change=(parsed_value) -> nothing,
        on_focus=() -> nothing,
        on_blur=() -> nothing
    )

Form field for entering numbers. New values are parsed on focus loss.

## Arguments
- `state::EditorState`: Initial state of the text box.
- `type::Type`: The numeric type to parse the input as (default is `Float64`). Positional, not a keyword: a keyword call packs its values into a named tuple, where a type is only a `DataType`, so the call is left to run time and `juliac --trim` refuses it.
- `style::TextEditorStyle`: Style for the text field.
- `on_state_change::Function`: Callback for when the state changes. Must update a state ref or similar.
- `on_change::Function`: Optional callback for when parsing succeeds. Passes the parsed value in specified type.
- `on_focus::Function`: Optional callback for when the component gains focus.
- `on_blur::Function`: Optional callback for when the component loses focus.
"""
function NumberField(
    state::EditorState=EditorState(),
    type::Type{T}=Float64;
    style::TextEditorStyle=TextBoxStyle(border_width=1.0f0),
    on_state_change::F1=(new_state::EditorState) -> nothing,
    on_change::F2=(parsed_value) -> nothing,
    on_focus::F3=() -> nothing,
    on_blur::F4=() -> nothing
) where {T,F1,F2,F3,F4}  # `T`, `F1`, `F2`, `F3`, `F4`: an argument only passed on is compiled for `Type` or `Function` otherwise
    return FormattedTextField(
        state;
        parser=create_number_parser(type),
        validator=create_number_validator(type),
        style=style,
        on_state_change=on_state_change,
        on_change=on_change,
        on_focus=on_focus,
        on_blur=on_blur
    )
end