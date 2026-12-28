include("tree_style.jl")
include("tree_node.jl")
include("tree_state.jl")
include("utilities.jl")
export tree_from_walkdir
include("tree_cache.jl")

struct TreeView <: AbstractView
    state::TreeState
    indent::Float32
    style::TreeStyle
    on_state_change::StateCallback{TreeState}  # Callback for state changes (expand/collapse/select)
    on_select::Callback{Nothing,Tuple{String,String}}        # Callback for file selection (path, name)
    on_context_menu::Callback{Nothing,Tuple{String,Bool,Float32,Float32}}  # (path, is_folder, x, y)
    drop_target::Union{Nothing,String}  # The folder row drawn as where a drag would land ("" the root)
    menu_item::Union{Nothing,String}    # The row a context menu is open on, drawn as hovered ("" the root)
end

"""
    Tree(state; indent, style, on_state_change, on_select, on_context_menu, drop_target, menu_item)

A folder tree. A left click opens or closes a folder and selects a file (`on_select(path, name)`); a
right press on a row asks for its menu, `on_context_menu(path, is_folder, x, y)` with the cursor in
window points — the root's row is the path `""`. `drop_target` names a folder row to draw as the place
a drag held over the tree would land, as `selected_background`. `menu_item` names the row a menu is
open on, drawn as hovered while the pointer is away on the menu.
"""
function Tree(
    state::TreeState;
    indent=18f0,
    style=TreeStyle(),
    on_state_change::F1=(new_state) -> nothing,
    on_select::F2=(path, name) -> nothing,
    on_context_menu::F3=(path, is_folder, x, y) -> nothing,
    drop_target::Union{Nothing,String}=nothing,
    menu_item::Union{Nothing,String}=nothing
) where {F1,F2,F3}  # `F1`, `F2`, `F3`: an argument only passed on is compiled for `Function` otherwise
    return TreeView(state, indent, style,
        wrap_callback(StateCallback{TreeState}, on_state_change),
        wrap_callback(Callback{Nothing,Tuple{String,String}}, on_select),
        wrap_callback(Callback{Nothing,Tuple{String,Bool,Float32,Float32}}, on_context_menu),
        drop_target, menu_item)
end

"""
    visible_tree_rows(state) -> Vector{Tuple{String,TreeNode}}

The rows a tree draws, top to bottom, each with its path: the root first (as `""`), then its children
and the children of every open folder below — the walk `render_tree_content` draws.
"""
function visible_tree_rows(state::TreeState)::Vector{Tuple{String,TreeNode}}
    return Tuple{String,TreeNode}[(path, node) for (path, node, _) in tree_rows(state)]
end

"""
    tree_rows(state) -> Vector{Tuple{String,TreeNode,Int}}

`visible_tree_rows` with each row's depth: the root 0, always open; below it, a folder's children
only while it is in `open_folders`. Measuring, drawing and clicking all walk these, a row 22 points
tall — a list rather than a recursion each, as a closure that calls itself is a boxed variable,
which `juliac --trim` cannot compile.
"""
function tree_rows(state::TreeState)::Vector{Tuple{String,TreeNode,Int}}
    rows = Tuple{String,TreeNode,Int}[]
    tree = state.tree
    (tree === nothing || isempty(tree.children)) && return rows
    push!(rows, ("", tree, 0))
    return push_tree_rows!(rows, tree, "", 1, state.open_folders)
end

function push_tree_rows!(rows::Vector{Tuple{String,TreeNode,Int}}, node::TreeNode, parent_path::String,
    depth::Int, open_folders::Set{String})::Vector{Tuple{String,TreeNode,Int}}
    for child in node.children
        path = parent_path == "" ? child.name : joinpath(parent_path, child.name)
        push!(rows, (path, child, depth))
        child.is_folder && child.name in open_folders && push_tree_rows!(rows, child, path, depth + 1, open_folders)
    end
    return rows
end

"""
    tree_row_at(view, x, y, width, height, point_x, point_y) -> Union{Nothing,Tuple{String,Bool}}

The row of a tree laid out at `(x, y, width, height)` under the point, as its path (the root `""`) and
whether it is a folder; `nothing` off the rows, or where a scroll area has clipped them (`hit_test`).
"""
function tree_row_at(view::TreeView, x::Float32, y::Float32, width::Float32, height::Float32,
    point_x::Float32, point_y::Float32)::Union{Nothing,Tuple{String,Bool}}
    rows = visible_tree_rows(view.state)
    hit_test(x, y, width, length(rows) * 22f0, point_x, point_y) || return nothing
    index = floor(Int, (point_y - y) / 22f0) + 1
    1 <= index <= length(rows) || return nothing
    path, node = rows[index]
    return (path, node.is_folder)
end

function measure(view::TreeView)::Tuple{Float32,Float32}
    # One 22-point row per node drawn: the root, its children, and the children of every open
    # folder below.
    return (Inf32, length(tree_rows(view.state)) * 22f0)
end

# A row is one fixed height whatever the width, so the tree is as tall as its visible rows — what a
# scroll area holding it asks.
measure_height(view::TreeView, ::Float32)::Float32 = measure(view)[2]

function apply_layout(view::TreeView, x::Float32, y::Float32, width::Float32, height::Float32)
    return (x, y, width, height)
end

function interpret_view(view::TreeView, x_points::Float32, y_points::Float32, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)

    #TODO this is a place we should use multiple dispatch on two methods, using backend as arg.
    # A vector backend has no texture to cache or blit, and content rendered into the cache's
    # framebuffer would land at that framebuffer's origin. Draw straight to the destination
    # instead (see `vector_output`).
    if vector_output(current_backend())
        render_tree_content(view, x_points, y_points, width_points, height_points, projection_matrix,
            cursor_position, window_size)
        return
    end

    # Get DPI scaling to convert logical points to pixel coordinates
    scale_factor = render_scale()

    # The framebuffer is rendered in pixel coordinates to get the highest quality
    cache_width_pixels, cache_height_pixels = render_cache_pixel_size(width_points, height_points, scale_factor)

    # Ensure minimum cache size to avoid zero-sized framebuffers
    if cache_width_pixels <= 0 || cache_height_pixels <= 0
        return  # Skip rendering if size is invalid
    end

    bounds_points = (x_points, y_points, width_points, height_points)
    bounds_pixels = (Float32(x_points) * scale_factor, Float32(y_points) * scale_factor, Float32(cache_width_pixels), Float32(cache_height_pixels))

    cache = get_render_cache(view.state.cache_id)

    # Tree render cache logic
    content_hash = hash((hash_tree_content(view.state.tree, view.state, view.style), view.drop_target, view.menu_item))

    # Check if we need to invalidate cache
    needs_redraw = should_invalidate_cache(cache, content_hash, bounds_pixels)

    if needs_redraw || !cache.is_valid
        try
            if cache.framebuffer === nothing || cache.cache_width != cache_width_pixels || cache.cache_height != cache_height_pixels
                framebuffer, color_texture, depth_texture = create_render_framebuffer(cache_width_pixels, cache_height_pixels; with_depth=false)
                update_cache!(cache, framebuffer, color_texture, depth_texture, cache.last_content_hash, bounds_pixels)
            end
        catch e
            @warn "Failed to create plot framebuffer: $e"
            return  # Skip rendering if framebuffer creation fails
        end
        render_tree_to_framebuffer(view, cache, width_points, height_points, projection_matrix, cursor_position[1], cursor_position[2], window_size)
        cache.is_valid = true
    end

    # If cache is valid and has a color texture, draw it
    if cache.is_valid && cache.color_texture !== nothing
        draw_cached_texture(current_backend(), cache.color_texture, x_points, y_points, width_points, height_points, projection_matrix)
        return
    end
end

function render_tree_to_framebuffer(view::TreeView, cache::RenderCache, width_points::Float32, height_points::Float32, projection_matrix::Mat4{Float32}, mouse_x::Float32, mouse_y::Float32, window_size::Size)
    # The enclosing scissor rect (a scroll area's viewport) is in window pixels and means nothing
    # in this framebuffer, whose origin is the tree's corner: left on, it cut away the tree's
    # left edge and bottom rows by however far the tree sat from the window's corner, and the
    # clipped texture was then cached. The scroll area clips the blit instead.
    without_scissor_clip() do
        push_framebuffer!(cache.framebuffer)
        push_viewport!(Int32(0), Int32(0), cache.cache_width, cache.cache_height)

        try
            # Clear framebuffer
            clear_color_buffer(0.0f0, 0.0f0, 0.0f0, 0.0f0; depth=true) # Transparent: the panel behind shows through

            # Create framebuffer-specific projection matrix in points
            fb_projection = get_orthographic_matrix(0.0f0, width_points, height_points, 0.0f0, -1.0f0, 1.0f0)

            # Draw the tree into the framebuffer using shared function
            render_tree_content(view, 0.0f0, 0.0f0, width_points, height_points, fb_projection, Point2f(mouse_x, mouse_y), window_size)
        finally
            pop_viewport!()
            pop_framebuffer!()
        end
    end
end

"""
Render the tree content (shared between direct and framebuffer drawing)
"""
function render_tree_content(view::TreeView, x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    for (index, (path, node, depth)) in enumerate(tree_rows(view.state))
        # The root is selected by its own name; its row's path is "".
        draw_tree_row(view, node, depth, depth == 0 ? node.name : path, x, y + 22f0 * (index - 1), width,
            projection_matrix, cursor_position, window_size)
    end
end

"""One row of a tree: its background when it is hovered, pressed, selected or a drop target, and its name."""
function draw_tree_row(view::TreeView, node::TreeNode, depth::Int, current_path::String, x::Float32, row_y::Float32,
    width::Float32, projection_matrix::Mat4{Float32}, cursor_position::Point2f, window_size::Size)
    # Root node: always expanded, no marker
    if depth == 0
        text = node.name
    else
        is_open = node.is_folder && (node.name in view.state.open_folders)
        marker = node.is_folder ? (is_open ? "▼" : "▶") : ""
        marker_text = marker != "" ? marker * " " : ""
        text = marker_text * node.name
    end

    is_selected = current_path == view.state.selected_item
    row_path = depth == 0 ? "" : current_path
    is_hovered = (depth > 0 && current_path == view.state.hovered_item) || view.menu_item == row_path
    is_active = depth > 0 && current_path == view.state.pressed_item
    is_drop_target = view.drop_target !== nothing && view.drop_target == row_path

    # Draw row background for drop target / hovered / active / selected rows
    row_bg_color = if is_drop_target
        view.style.selected_background
    elseif is_active
        view.style.active_background
    elseif is_hovered
        view.style.hover_background
    elseif is_selected
        view.style.selected_background
    else
        nothing
    end

    if row_bg_color !== nothing
        bg_x = x + 2.0f0
        bg_y = row_y + 1.0f0
        bg_width = max(0.0f0, width - 4.0f0)
        bg_height = 20.0f0
        bg_vertices = generate_rectangle_vertices(bg_x, bg_y, bg_width, bg_height)
        draw_rounded_rectangle(
            current_backend(),
            bg_vertices,
            bg_width,
            bg_height,
            row_bg_color,
            row_bg_color,
            0.0f0,
            view.style.corner_radius,
            projection_matrix,
            1.0f0
        )
    end

    style = if is_active
        view.style.active_text
    elseif is_hovered
        view.style.hover_text
    elseif is_selected
        view.style.selected_text
    else
        view.style.normal_text
    end

    interpret_view(TextLabel(text; style=style, horizontal_align=:left, wrap_text=false), x + view.indent * depth, row_y, width - view.indent * depth, 22f0, projection_matrix, cursor_position, window_size)
    return nothing
end

function detect_click(view::TreeView, mouse_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32)::Union{ClickResult,Nothing}
    z = Int32(parent_z + 1)
    hovered_item::Union{String,Nothing} = nothing
    click_action::Union{VoidCallback,Nothing} = nothing

    # Guard: do nothing if tree is missing or empty
    if view.state.tree === nothing || isempty(view.state.tree.children)
        if view.state.hovered_item !== nothing || view.state.pressed_item !== nothing
            view.on_state_change(TreeState(view.state; hovered_item=nothing, pressed_item=nothing))
        end
        return nothing
    end

    mouse_x, mouse_y = Float32(mouse_state.x), Float32(mouse_state.y)
    for (index, (path, node, depth)) in enumerate(tree_rows(view.state))
        row_y = y + 22f0 * (index - 1)
        # Root node: do not allow expand/collapse or selection — but it has a menu
        if depth == 0
            if mouse_state.mouse_down[RightButton] && hit_test(x, row_y, width, 22f0, mouse_x, mouse_y)
                click_action = wrap_callback(VoidCallback, () -> view.on_context_menu("", true, mouse_x, mouse_y))
            end
            continue
        end
        # Clip-aware (`hit_test`) rather than a bare bounds check: a tree taller than the scroll
        # area holding it has rows whose layout rects lie outside the viewport, over whatever is
        # drawn below it, and those rows must not be hoverable or clickable there.
        row_x = x + view.indent * depth
        hit_test(row_x, row_y, x + width - row_x, 22f0, mouse_x, mouse_y) || continue
        hovered_item = path
        action = tree_row_action(view, mouse_state, node, path, mouse_x, mouse_y)
        action === nothing || (click_action = action)
    end

    new_pressed_item = view.state.pressed_item
    if mouse_state.mouse_down[LeftButton]
        new_pressed_item = hovered_item
    elseif mouse_state.mouse_up[LeftButton]
        new_pressed_item = nothing
    end

    if click_action === nothing && (hovered_item != view.state.hovered_item || new_pressed_item != view.state.pressed_item)
        view.on_state_change(TreeState(view.state; hovered_item=hovered_item, pressed_item=new_pressed_item))
    end

    if click_action !== nothing
        return ClickResult(z, click_action)
    end

    return nothing
end
"""
What a press on the row of `node` at `path` does, if anything: a right press opens its menu, and a
release over the row it was pressed on opens or closes a folder, or selects a file.
"""
function tree_row_action(view::TreeView, mouse_state::InputState, node::TreeNode, path::String,
    mouse_x::Float32, mouse_y::Float32)::Union{Nothing,VoidCallback}
    action = nothing
    if mouse_state.mouse_down[RightButton]
        action = wrap_callback(VoidCallback, () -> view.on_context_menu(path, node.is_folder, mouse_x, mouse_y))
    end
    # Click is detected on mouse-up, but only if this row had mouse-down first.
    (mouse_state.mouse_up[LeftButton] && view.state.pressed_item == path) || return action
    if node.is_folder
        return wrap_callback(VoidCallback, () -> begin
            new_open = copy(view.state.open_folders)
            node.name in new_open ? delete!(new_open, node.name) : push!(new_open, node.name)
            view.on_state_change(TreeState(view.state.tree; open_folders=new_open,
                selected_item=view.state.selected_item, hovered_item=path, pressed_item=nothing))
        end)
    end
    return wrap_callback(VoidCallback, () -> begin
        view.on_state_change(TreeState(view.state.tree; open_folders=view.state.open_folders,
            selected_item=path, hovered_item=path, pressed_item=nothing))
        view.on_select(path, node.name)
    end)
end
