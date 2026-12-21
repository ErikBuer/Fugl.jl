"""
Generate a content hash for all rendering-relevant tree state
"""
function hash_tree_content(tree::Union{TreeNode,Nothing}, state::TreeState, style::TreeStyle)
    h = hash(typeof(tree))
    if tree !== nothing
        h = hash_tree_nodes(tree, h)
    end
    # The items one at a time: each may be `nothing`, and a tuple holding a `Union` is hashed by a
    # call `juliac --trim` cannot resolve.
    h = hash(state.open_folders, h)
    h = hash(state.selected_item, hash(state.hovered_item, hash(state.pressed_item, h)))
    h = hash((style.normal_text, style.hover_text, style.hover_background,
            style.selected_text, style.selected_background,
            style.active_text, style.active_background, style.corner_radius), h)
    return h
end
"""Every node of the tree below and including `node`, by name, kind and number of children."""
function hash_tree_nodes(node::TreeNode, h::UInt)::UInt
    h = hash((node.name, node.is_folder, length(node.children)), h)
    for child in node.children
        h = hash_tree_nodes(child, h)
    end
    return h
end
