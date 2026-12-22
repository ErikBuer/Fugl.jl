# ScrollArea

The `ScrollArea` component provides scrollable containers for content that exceeds the available viewport size. It supports both vertical and horizontal scrolling with customizable scrollbar styling.

## Basic Vertical ScrollArea

```@example ScrollArea
using Fugl
using Fugl: VerticalScrollArea, Table, TableStyle, TextStyle, Card, VerticalScrollState, ScrollAreaStyle, ContainerStyle
using Main.DocsPalette

function MyApp()
    # Create large content that needs scrolling
    headers = ["ID", "Name", "Value", "Category"]
    data = Vector{Vector{String}}()

    for i in 1:30
        push!(data, [
            string(i),
            "Item $i",
            "Value $(i * 10)",
            "Category $(i % 5 + 1)"
        ])
    end

    # Create table as scrollable content
    table = Table(
        headers,
        data,
        style=demo_table(
            header_background_color=RAISED,
            header_text_style=TextStyle(size_points=14, color=TEXT),
            cell_background_color=SURFACE,
            cell_alternate_background_color=SURFACE,
            cell_text_style=TextStyle(size_points=12, color=TEXT),
            show_grid=true,
            grid_color=BORDER,
            cell_padding=8.0f0
        )
    )

    scroll_state = Ref(VerticalScrollState())

    # Card style
    card_style = ContainerStyle(
        background_color=SURFACE,
        border_color=BORDER,
        border_width=1.5f0,
        corner_radius=8.0f0,
        padding=15.0f0
    )

    card_title_style = TextStyle(
        size_points=18,
        color=TEXT
    )

    Card(
        "Basic Vertical ScrollArea",
        VerticalScrollArea(
            table,
            scroll_state=scroll_state[],
            on_scroll_change=(new_state) -> scroll_state[] = new_state
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "scroll_basic.svg", 812, 400)
nothing # hide
```

![Basic ScrollArea](scroll_basic.svg)

## Interactive ScrollArea with Table

```@example ScrollArea
using Fugl: VerticalScrollArea, Table, TableStyle, TextStyle, Card, VerticalScrollState, ScrollAreaStyle, ContainerStyle
using Main.DocsPalette

function MyApp()
    # Create interactive table data
    headers = ["ID", "Name", "Value"]
    data = Vector{Vector{String}}()

    for i in 1:50
        push!(data, [
            string(i),
            "Item $i",
            "Value $(i * 10)"
        ])
    end

    # Create interactive table
    table = Table(
        headers,
        data,
        style=demo_table(
            header_background_color=RAISED,
            header_text_style=TextStyle(size_points=14, color=TEXT),
            header_height=30.0f0,
            cell_background_color=SURFACE,
            cell_alternate_background_color=SURFACE,
            cell_text_style=TextStyle(size_points=12, color=TEXT),
            cell_height=25.0f0,
            show_grid=true,
            grid_color=BORDER,
            cell_padding=6.0f0
        ),
        on_cell_click=(row, col) -> begin
            if row <= length(data) && col <= length(headers)
                println("Clicked row $row ($(headers[col])): $(data[row][col])")
            end
        end
    )

    scroll_state = Ref(VerticalScrollState())

    # Dark scrollbar style
    scroll_style = ScrollAreaStyle(
        scrollbar_width=4.0f0,
        scrollbar_color=with_alpha(BORDER, 0.8),
        scrollbar_background_color=with_alpha(SURFACE, 0.3),
        scrollbar_hover_color=with_alpha(PRIMARY_LIGHT, 0.9),
        corner_color=with_alpha(SURFACE, 0.3)
    )

    # Card style
    card_style = ContainerStyle(
        background_color=SURFACE,
        border_color=BORDER,
        border_width=1.5f0,
        corner_radius=8.0f0,
        padding=15.0f0
    )

    card_title_style = TextStyle(
        size_points=18,
        color=TEXT
    )

    Card(
        "Interactive ScrollArea - Use mouse wheel to scroll, click cells",
        VerticalScrollArea(
            table,
            scroll_state=scroll_state[],
            style=scroll_style,
            show_scrollbar=true,
            on_scroll_change=(new_state) -> scroll_state[] = new_state,
            on_click=(x, y) -> println("Clicked in scroll area at: ($x, $y)")
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "scroll_interactive.svg", 812, 500)
nothing # hide
```

![Interactive ScrollArea](scroll_interactive.svg)

## Horizontal ScrollArea

```@example ScrollArea
using Fugl: HorizontalScrollArea, Row, Fugl.Text, TextStyle, Card, HorizontalScrollState, ScrollAreaStyle, Container, ContainerStyle
using Main.DocsPalette

function MyApp()
    # Create wide content that needs horizontal scrolling
    wide_items = [
        Container(
            Fugl.TextLabel("Item $i - This is a very long text that makes the content wide", 
                style=TextStyle(size_points=14, color=TEXT)),
            style=ContainerStyle(
                background_color=SURFACE,
                border_color=BORDER,
                border_width=1.0f0,
                corner_radius=4.0f0,
                padding=10.0f0
            )
        )
        for i in 1:15
    ]

    wide_content = Padding(Row(wide_items, spacing=10.0f0), 5.0f0)

    scroll_state = Ref(HorizontalScrollState())

    # Dark horizontal scrollbar style
    scroll_style = ScrollAreaStyle(
        scrollbar_width=6.0f0,
        scrollbar_color=with_alpha(BORDER, 0.8),
        scrollbar_background_color=with_alpha(SURFACE, 0.5),
        scrollbar_hover_color=SURFACE,
        corner_color=with_alpha(SURFACE, 0.8)
    )

    # Card style
    card_style = ContainerStyle(
        background_color=SURFACE,
        border_color=BORDER,
        border_width=1.5f0,
        corner_radius=8.0f0,
        padding=15.0f0
    )

    card_title_style = TextStyle(
        size_points=18,
        color=TEXT
    )

    Card(
        "Horizontal ScrollArea - Use mouse wheel to scroll horizontally",
        HorizontalScrollArea(
            wide_content,
            scroll_state=scroll_state[],
            style=scroll_style,
            show_scrollbar=true,
            on_scroll_change=(new_state) -> scroll_state[] = new_state
        ),
        style=card_style,
        title_style=card_title_style
    )
end

screenshot(MyApp, "scroll_horizontal.svg", 812, 200)
nothing # hide
```

![Horizontal ScrollArea](scroll_horizontal.svg)
