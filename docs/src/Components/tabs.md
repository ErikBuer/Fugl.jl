# Tabs

## Basic Usage

The Tabs component requires user-managed state to track the selected tab index.

```@example Tabs
using Fugl
using Main.DocsPalette

selected_tab_dark = Ref(1)

# Dark background colors
main_bg = BACKGROUND
tab_area_bg = SURFACE
tab_bg_color = SURFACE
selected_border = PRIMARY_LIGHT
unselected_border = BORDER

function MyApp()
    Container(
        Column([
            Fugl.TextLabel("Tabs"; style=TextStyle(size_points=22, color=TEXT)),
            Container(
                Tabs(
                    [
                        ("Overview", Fugl.TextLabel("Content of overview tab"; style=TextStyle(color=TEXT))),
                        ("Settings", Fugl.TextLabel("Content of settings tab"; style=TextStyle(color=TEXT))),
                        ("About", Fugl.TextLabel("Content of about tab"; style=TextStyle(color=TEXT)))
                    ];
                    selected_index=selected_tab_dark[],
                    on_tab_change=(index) -> selected_tab_dark[] = index,
                    style=demo_tabs(tab_height=38.0f0),
                    normal_style=demo_tab(
                        background_color=tab_bg_color,
                        border_color=unselected_border,
                        border_width=2.0f0,
                        corner_radius=6.0f0,
                    ),
                    selected_style=demo_selected_tab(
                        background_color=tab_bg_color,
                        border_color=selected_border,
                        border_width=2.0f0,
                        corner_radius=6.0f0,
                        text_style=TextStyle(size_points=14, color=TEXT),
                    ),
                );
                style=ContainerStyle(
                    background_color=tab_area_bg,
                    padding=8.0f0,
                    corner_radius=8.0f0
                )
            )
        ]);
        style=ContainerStyle(background_color=main_bg)
    )
end

screenshot(MyApp, "tabs_basic.svg", 600, 300);
nothing #hide
```

![Tabs](tabs_basic.svg)

## Tab Corner Radius

Customize the appearance of tabs with rounded corners.

```@example Tabs

tab_state1 = Ref(1)
tab_state2 = Ref(1)

function MyApp()
    Container(
        Column([
            Fugl.TextLabel("No rounded corners"; style=TextStyle(size_points=14, color=TEXT)),
            Tabs(
                [
                    ("Tab 1", Fugl.TextLabel("Content 1", style=demo_text())),
                    ("Tab 2", Fugl.TextLabel("Content 2", style=demo_text())),
                    ("Tab 3", Fugl.TextLabel("Content 3", style=demo_text()))
                ];
                selected_index=tab_state1[],
                on_tab_change=(i) -> tab_state1[] = i,
                normal_style=demo_tab(corner_radius=0.0f0),
                selected_style=demo_selected_tab(
                    background_color=BORDER,
                    border_color=PRIMARY_LIGHT,
                    corner_radius=0.0f0,
                    text_style=TextStyle(size_points=14, color=TEXT),
                ),
            ),
            Fugl.TextLabel("Rounded corners (12px)"; style=TextStyle(size_points=14, color=TEXT)),
            Tabs(
                [
                    ("Tab 1", Fugl.TextLabel("Content 1", style=demo_text())),
                    ("Tab 2", Fugl.TextLabel("Content 2", style=demo_text())),
                    ("Tab 3", Fugl.TextLabel("Content 3", style=demo_text()))
                ];
                selected_index=tab_state2[],
                on_tab_change=(i) -> tab_state2[] = i,
                normal_style=demo_tab(corner_radius=12.0f0),
                selected_style=demo_selected_tab(
                    background_color=BORDER,
                    border_color=PRIMARY_LIGHT,
                    corner_radius=12.0f0,
                    text_style=TextStyle(size_points=14, color=TEXT),
                ),
            )
        ]),
        style=demo_page()
    )
end

screenshot(MyApp, "tabs_corners.svg", 600, 250);
nothing #hide
```

![Tab Corner Radius](tabs_corners.svg)

## Text Style Customization

Customize the appearance of tab text.

```@example Tabs

tab_custom = Ref(2)

custom_text = TextStyle(size_points=16, color=TEXT)
custom_selected = TextStyle(size_points=16, color=SECONDARY)

function MyApp()
    Container(
        Tabs(
            [
                ("Home", Fugl.TextLabel("Home page content", style=demo_text())),
                ("Profile", Fugl.TextLabel("User profile", style=demo_text())),
                ("Settings", Fugl.TextLabel("Application settings", style=demo_text()))
            ];
            selected_index=tab_custom[],
            on_tab_change=(i) -> tab_custom[] = i,
            style=demo_tabs(tab_height=45.0f0),
            normal_style=demo_tab(
                background_color=RAISED,
                corner_radius=8.0f0,
                text_style=custom_text,
            ),
            selected_style=demo_selected_tab(
                background_color=RAISED,
                corner_radius=8.0f0,
                text_style=custom_selected,
            ),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "tabs_text.svg", 600, 200);
nothing #hide
```

![Tab Text Style](tabs_text.svg)

## Hover Style

`hover_style` is applied to unselected tabs when the cursor is over them, giving visual feedback before clicking.

```@example Tabs

tab_hover = Ref(1)

function MyApp()
    Container(
        Tabs(
            [
                ("Home",     Fugl.TextLabel("Home page content", style=demo_text())),
                ("Profile",  Fugl.TextLabel("User profile", style=demo_text())),
                ("Settings", Fugl.TextLabel("Application settings", style=demo_text()))
            ];
            selected_index=tab_hover[],
            on_tab_change=(i) -> tab_hover[] = i,
            style=demo_tabs(tab_height=40.0f0),
            normal_style=demo_tab(
                background_color=RAISED,
                border_color=BORDER,
                border_width=2.0f0,
                corner_radius=6.0f0,
            ),
            selected_style=demo_selected_tab(
                background_color=RAISED,
                border_color=PRIMARY_LIGHT,
                border_width=2.0f0,
                corner_radius=6.0f0,
                text_style=TextStyle(size_points=14, color=TEXT),
            ),
            hover_style=demo_tab(
                background_color=BORDER,
                border_color=BORDER,
                border_width=2.0f0,
                corner_radius=6.0f0,
                text_style=TextStyle(size_points=14, color=TEXT),
            ),
        ),
        style=demo_page()
    )
end

screenshot(MyApp, "tabs_hover.svg", 600, 200);
nothing #hide
```

![Hover Style](tabs_hover.svg)

## Fixed Width Tabs

Tabs can have fixed or flexible widths. Use `NaN32` for flexible tabs that share space equally, or specify a width in pixels for fixed-width tabs. This is useful for creating special tabs like "add new" buttons.

```@example Tabs



selected_tab_fixed = Ref(1)
tab_list = Ref([
    ("Tab 1", Fugl.TextLabel("First tab content"; style=TextStyle(color=TEXT)), NaN32),
    ("Tab 2", Fugl.TextLabel("Second tab content"; style=TextStyle(color=TEXT)), NaN32),
    ("+", Empty(), 40.0f0)
])

function MyApp()
    # Handle tab clicks
    on_tab_click = (index) -> begin
        if index == length(tab_list[])  # Clicked the "+" tab
            # Add a new tab before the "+" tab
            new_tab_num = length(tab_list[]) 
            new_tab = ("Tab $new_tab_num", Fugl.TextLabel("Content $new_tab_num"; style=TextStyle(color=TEXT)), NaN32)
            tab_list[] = vcat(tab_list[][1:end-1], [new_tab], [tab_list[][end]])
            selected_tab_fixed[] = new_tab_num
        else
            selected_tab_fixed[] = index
        end
    end

    Container(
        Column([
            Fugl.TextLabel("Click + to add new tabs"; style=TextStyle(size_points=14, color=TEXT)),
            Tabs(
                tab_list[];
                selected_index=selected_tab_fixed[],
                on_tab_change=on_tab_click,
                style=demo_tabs(tab_height=38.0f0),
                normal_style=demo_tab(
                    background_color=RAISED,
                    border_color=BORDER,
                    border_width=1.5f0,
                    corner_radius=6.0f0,
                ),
                selected_style=demo_selected_tab(
                    background_color=PRIMARY_LIGHT,
                    border_color=PRIMARY_LIGHT,
                    border_width=1.5f0,
                    corner_radius=6.0f0,
                    text_style=TextStyle(size_points=14, color=BACKGROUND),
                ),
            )
        ]);
        style=ContainerStyle(
            background_color=BACKGROUND,
            padding=10.0f0
        )
    )
end

screenshot(MyApp, "tabs_fixed_width.svg", 600, 200);
nothing #hide
```

![Fixed Width Tabs](tabs_fixed_width.svg)
