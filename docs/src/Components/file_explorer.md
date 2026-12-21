# FileExplorer

A minimalistic file and directory browser. It renders a flat, scrollable list of the
entries in `current_dir`, with expandable sub-directories. Interaction is purely
click-based:

## Basic Usage

```@example FileExplorer
using Fugl
using Main.DocsPalette

fe_state = Ref(FileExplorerState(homedir()))

function MyApp()
    return Card("FileExplorer",
        FileExplorer(
            fe_state[];
            on_state_change=(ns) -> fe_state[] = ns,
            on_open=(abs_path, name, is_dir) -> println("Opened: $abs_path"),
            style=demo_file_explorer()
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "file_explorer_basic.svg", 400, 340);
nothing #hide
```

![FileExplorer basic](file_explorer_basic.svg)

## Inside a Scroll Area

Wrap the explorer in a `VerticalScrollArea` so that large directories can be scrolled.

```@example FileExplorer
fe_state     = Ref(FileExplorerState(homedir()))
scroll_state = Ref(VerticalScrollState())

function MyApp()
    return Card("File Explorer",
        VerticalScrollArea(
            FileExplorer(
                fe_state[];
                on_state_change=(ns) -> fe_state[] = ns,
                style=demo_file_explorer()
            );
            scroll_state=scroll_state[],
            on_scroll_change=(ns) -> scroll_state[] = ns,
            style=demo_scroll_area()
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "file_explorer_scroll.svg", 400, 340);
nothing #hide
```

![FileExplorer in scroll area](file_explorer_scroll.svg)

## Custom Icons

`dir_icon` and `file_icon` set the default glyphs; `extension_icons` overrides the
file icon per extension. All icons are single `Char` values — only monochrome glyphs
from the loaded font are supported (no emoji).

```@example FileExplorer
fe_state     = Ref(FileExplorerState(homedir()))
scroll_state = Ref(VerticalScrollState())

function MyApp()
    return Card( "File Explorer",
        VerticalScrollArea(
            FileExplorer(
                fe_state[];
                dir_icon  = '▸',
                file_icon = '·',
                extension_icons = Dict{String,Char}(
                    ".jl"   => '◆',
                    ".md"   => '§',
                    ".toml" => '≡',
                    ".txt"  => '≡',
                ),
                on_state_change=(ns) -> fe_state[] = ns,
                style=demo_file_explorer()
            );
            scroll_state=scroll_state[],
            on_scroll_change=(ns) -> scroll_state[] = ns,
            style=demo_scroll_area()
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "file_explorer_icons.svg", 400, 340);
nothing #hide
```

![FileExplorer with custom icons](file_explorer_icons.svg)

## Style Customisation

Use `FileExplorerStyle` to control colours, row height, and indent width.

```@example FileExplorer
fe_state     = Ref(FileExplorerState(homedir()))
scroll_state = Ref(VerticalScrollState())

custom_style = FileExplorerStyle(
    row_height       = 26.0f0,
    indent           = 20.0f0,
    background_color = SURFACE,
    normal_style     = TextStyle(size_points=13, color=TEXT),
    selected_style   = TextStyle(size_points=13, color=TEXT),
    dir_color        = PRIMARY_LIGHT,
    selected_bg      = PRIMARY,
    hover_bg         = BORDER,
)

function MyApp()
    return Card("File Explorer",
        VerticalScrollArea(
            FileExplorer(
                fe_state[];
                style=custom_style,
                on_state_change=(ns) -> fe_state[] = ns,
            );
            scroll_state=scroll_state[],
            on_scroll_change=(ns) -> scroll_state[] = ns,
            style=demo_scroll_area()
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "file_explorer_style.svg", 400, 340);
nothing #hide
```

![FileExplorer styled](file_explorer_style.svg)
