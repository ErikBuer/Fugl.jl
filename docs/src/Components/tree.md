# Tree

A tree componnent, primarily intended to show file structure/select files.

```@example Tree
using Fugl
using Main.DocsPalette

function MyApp()
    project_dir = pwd()
    items = [item for item in walkdir(project_dir)]
    root_node = tree_from_walkdir(items)
    tree_state = Ref(TreeState(root_node))

    Container(
        Card(
            "Explorer",
            Tree(
                tree_state[];
                style = demo_tree(selected_text = TextStyle(color = PRIMARY_LIGHT, size_points = 14)),
                on_state_change = (new_state) -> tree_state[] = new_state,
                on_select = (path, name) -> println("Selected: $name at $path")
            ),
            style = demo_card(),
            title_style = demo_title(size_points = 16)
        ),
        style = demo_page(padding = 15.0f0)
    )
end

screenshot(MyApp, "tree_example.svg", 400, 600);
nothing #hide
```

![Tree Example](tree_example.svg)

## Empty contents

```@example Tree
function MyApp()
    tree_state = Ref(TreeState(nothing))
    Card("Explorer", Tree(tree_state[]; style = demo_tree()); style = demo_card(), title_style = demo_title())
end

screenshot(MyApp, "tree_empty_example.svg", 400, 120);
nothing #hide
```

![Empty Tree Example](tree_empty_example.svg)

---

```@example Tree
function MyApp()
    empty_node = TreeNode("EmptyFolder", TreeNode[], true)
    tree_state = Ref(TreeState(empty_node; open_folders=Set([empty_node.name])))
    Card("Explorer", Tree(tree_state[]; style = demo_tree()); style = demo_card(), title_style = demo_title())
end

screenshot(MyApp, "tree_empty_folder_example.svg", 400, 120);
nothing #hide
```

![Empty Folder Example](tree_empty_folder_example.svg)
