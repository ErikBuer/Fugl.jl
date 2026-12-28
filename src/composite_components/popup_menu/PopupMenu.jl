include("popup_menu_state.jl")

struct PopupMenuView <: AbstractView
    child::AnyView
    options::Vector{String}
    style::FloatingMenuStyle
    width::Float32
    state::PopupMenuState
    on_state_change::StateCallback{PopupMenuState}
    on_select::IntCallback
end

"""
    PopupMenu(child, options; style=FloatingMenuStyle(), width=200.0f0, state=PopupMenuState(),
              on_state_change=(new_state) -> nothing, on_select=(index) -> nothing)

A floating text menu over `child`, opened by its owner rather than by a click of its own: it
shows whenever `state.is_open`, with its top-left corner at `(state.anchor_x, state.anchor_y)`
in window points, shifted inward only as far as needed to stay inside the window.
`open_popup_menu(input_state)` is that state at the cursor.

This is the menu for a child that decides for itself when a menu belongs — a canvas offering one
only when the right-click lands on one of its elements, with options depending on what was hit.
`ContextMenu` is the other case: any right-click on its child opens the same list. Both draw and
hit-test their rows through the `FloatingMenu` primitives, so they look and behave alike.

Behavior while open:
- A row is chosen by pressing and releasing on that same row (`on_select(index)`), after which
  the menu closes.
- Over the panel, nothing beneath it sees the mouse: a scroll over the menu does not also zoom
  the view behind it, and a click on a row does not also click what is under the row.
- A press of any mouse button outside the panel closes it and still reaches `child`, so
  right-clicking somewhere else can reopen it there.
- Escape closes it.
- Discrete ("hard") wheel-scroll, one row per tick, when there are more options than
  `style.max_visible_items`.

# Examples
```jldoctest
julia> using Fugl

julia> state = PopupMenuState(is_open=true, anchor_x=40.0f0, anchor_y=60.0f0);

julia> view = PopupMenu(Fugl.TextLabel("Canvas"), ["Copy", "Cut"]; state=state);

julia> view isa Fugl.AbstractView
true
```
"""
function PopupMenu(
    child::AbstractView,
    options::Vector{String};
    style::FloatingMenuStyle=FloatingMenuStyle(),
    width::Float32=200.0f0,
    state::PopupMenuState=PopupMenuState(),
    on_state_change::F1=(new_state) -> nothing,
    on_select::F2=(index) -> nothing
)::PopupMenuView where {F1,F2}  # `F1`, `F2`: an argument only passed on is compiled for `Function` otherwise
    return PopupMenuView(child, options, style, width, state,
        wrap_callback(StateCallback{PopupMenuState}, on_state_change),
        wrap_callback(IntCallback, on_select))
end

measure(view::PopupMenuView)::Tuple{Float32,Float32} = measure(view.child)
measure_width(view::PopupMenuView, available_height::Float32)::Float32 = measure_width(view.child, available_height)
measure_height(view::PopupMenuView, available_width::Float32)::Float32 = measure_height(view.child, available_width)
preferred_width(view::PopupMenuView)::Bool = preferred_width(view.child)
preferred_height(view::PopupMenuView)::Bool = preferred_height(view.child)

popup_menu_showing(view::PopupMenuView)::Bool = view.state.is_open && !isempty(view.options)

function interpret_view(view::PopupMenuView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    interpret_view(view.child, x, y, width, height, projection_matrix, cursor_position, window_size)

    if popup_menu_showing(view)
        (mx, my, _) = floating_menu_geometry(view.state.anchor_x, view.state.anchor_y, view.width, length(view.options), view.style, window_size)
        add_overlay_function(() -> draw_floating_menu(view.options, view.state.menu, view.style, mx, my, view.width, projection_matrix, window_size))
    end
end

function detect_click(view::PopupMenuView, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    popup_menu_showing(view) || return detect_click(view.child, input_state, x, y, width, height, parent_z)

    state = view.state
    n_options = length(view.options)
    mouse_x, mouse_y = input_state.x, input_state.y
    window_size = Size(get_effective_window_size()...)
    (mx, my, _) = floating_menu_geometry(state.anchor_x, state.anchor_y, view.width, n_options, view.style, window_size)
    z = parent_z + FLOATING_MENU_Z_BUMP
    closed = PopupMenuState()

    if any(event -> Int(event.action) == Int(GLFW.PRESS) && event.key == Int32(GLFW.KEY_ESCAPE), input_state.key_events)
        return ClickResult(z, () -> view.on_state_change(closed))
    end

    if floating_menu_contains(mx, my, view.width, n_options, view.style, mouse_x, mouse_y)
        menu = state.menu
        if input_state.scroll_y != 0.0f0
            menu = step_floating_menu_scroll(menu, input_state.scroll_y, n_options, view.style)
        end
        if input_state.mouse_down[LeftButton]
            menu = floating_menu_press_item(mx, my, view.width, n_options, menu, view.style, mouse_x, mouse_y)
        end
        if input_state.mouse_up[LeftButton]
            (menu, selected) = floating_menu_release_item(mx, my, view.width, n_options, menu, view.style, mouse_x, mouse_y)
            if selected !== nothing
                return ClickResult(z, () -> begin
                    view.on_state_change(closed)
                    view.on_select(selected)
                end)
            end
        end
        hovered = floating_menu_item_at(mx, my, view.width, n_options, menu, view.style, mouse_x, mouse_y)
        menu = FloatingMenuState(menu; hover_index=hovered === nothing ? 0 : hovered)

        # Claimed even when nothing changed: the panel covers what is drawn under it.
        new_state = PopupMenuState(state; menu=menu)
        return ClickResult(z, () -> new_state == state || view.on_state_change(new_state))
    end

    # Outside the panel. Run at once rather than through a `ClickResult`, so the press still
    # reaches whatever is under the cursor — the same as `ContextMenu`'s click-outside close.
    if any(button -> input_state.mouse_down[button], (LeftButton, RightButton, MiddleButton))
        view.on_state_change(closed)
    elseif state.menu.hover_index != 0 || (input_state.mouse_up[LeftButton] && state.menu.pressed_index != 0)
        view.on_state_change(PopupMenuState(state; menu=FloatingMenuState(state.menu; hover_index=0, pressed_index=0)))
    end
    return detect_click(view.child, input_state, x, y, width, height, parent_z)
end
