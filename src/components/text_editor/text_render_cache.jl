using GeometryBasics: Mat4

"""
Generate a content hash for text components (TextBox/CodeEditor) that captures all rendering-relevant state
"""
function hash_text_content(text::String, style::Any, is_focused::Bool, cursor_pos::Any,
    selection_start, selection_end,
    scroll_offset_y::Int, scroll_offset_x::Float32)::UInt
    h = hash(text)
    h = hash(is_focused, h)

    # Hash cursor position if present
    if cursor_pos !== nothing
        h = hash((cursor_pos.line, cursor_pos.column), h)
    end

    # Hash selection if present. Each end on its own: a tuple of the two is not a concrete type,
    # and a call with one is a dynamic dispatch (which `juliac --trim` refuses).
    if selection_start !== nothing || selection_end !== nothing
        h = hash(selection_start, h)
        h = hash(selection_end, h)
    end

    # Hash scroll offsets
    h = hash((scroll_offset_y, scroll_offset_x), h)

    # Hash relevant style properties that affect rendering
    h = hash((
            style.text_style.size_points,
            style.text_style.color,
            style.background_color_focused,
            style.background_color_unfocused,
            style.border_color,
            style.border_width,
            style.border_color_focused,
            style.border_width_focused,
            style.corner_radius,
            style.padding,
            style.cursor_color,
            style.selection_color
        ), h)

    return h
end

"""
Check if text component cache should be invalidated
"""
function should_invalidate_text_cache(text::String, style::Any, is_focused::Bool, cursor_pos::Any, selection::Any, bounds::Tuple{Float32,Float32,Float32,Float32}, state)::Bool
    # Generate content hash for the text component
    selection_start, selection_end = selection === nothing ? (nothing, nothing) : selection
    content_hash = hash_text_content(text, style, is_focused, cursor_pos, selection_start, selection_end,
        state.scroll_offset_y, state.scroll_offset_x)

    # Get the cache using state's cache ID
    cache = get_render_cache(state.cache_id)

    # Use generic cache invalidation logic
    return should_invalidate_cache(cache, content_hash, bounds)
end
