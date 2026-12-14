# MultiSelectList

The `MultiSelectList` component displays a list of labeled rows where the user can select one or more items by clicking. Selected rows highlight and can be deselected by clicking again.

State is managed externally via `MultiSelectState`, following the same pattern as other form components.

## Basic Usage

```@example MultiSelectList
using Fugl
using Main.DocsPalette

options = ["Apple", "Banana", "Cherry", "Date", "Elderberry"]
list_state = Ref(MultiSelectState(length(options)))

function MyApp()
    Card(
        "Pick your fruits:",
        MultiSelectList(
            options,
            list_state[];
            on_state_change=(new_state) -> list_state[] = new_state,
            on_change=(selected) -> println("Selected indices: ", sort(collect(selected))),
            style=demo_multi_select()
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "multi_select_basic.svg", 400, 250);
nothing #hide
```

![Basic MultiSelectList](multi_select_basic.svg)

## Pre-selected Items

Pass a `Set{Int}` of 1-based indices to `MultiSelectState` to start with items already selected.

```@example MultiSelectList
toppings = ["Cheese", "Tomato", "Pepperoni", "Mushrooms", "Olives", "Jalapeños"]

# Start with Cheese and Pepperoni pre-selected
topping_state = Ref(MultiSelectState(length(toppings); selected_indices=Set([1, 3])))

function MyApp()
    Card(
        "Pizza toppings:",
        MultiSelectList(
            toppings,
            topping_state[];
            on_state_change=(new_state) -> topping_state[] = new_state,
            on_change=(selected) -> println("Toppings: ", sort(collect(selected))),
            style=demo_multi_select()
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "multi_select_preselected.svg", 400, 250);
nothing #hide
```

![Pre-selected MultiSelectList](multi_select_preselected.svg)

## Scrollable Long List

Wrap in a `VerticalScrollArea` and `FixedHeight` to make a long list scrollable.

```@example MultiSelectList
long_options = ["Option $i" for i in 1:20]
long_state   = Ref(MultiSelectState(length(long_options)))
scroll_state = Ref(VerticalScrollState())

function MyApp()
    Card("Long list in a scroll area:",
        FixedHeight(
            VerticalScrollArea(
                MultiSelectList(
                    long_options, long_state[];
                    style=demo_multi_select(),
                    on_state_change=(s) -> long_state[] = s,
                    on_change=(sel) -> println("Selected: ", sort(collect(sel))),
                );
                scroll_state=scroll_state[],
                on_scroll_change=(s) -> scroll_state[] = s,
                style=demo_scroll_area(),
            ),
            150.0f0
        );
        style=demo_card(), title_style=demo_title(),
    )
end

screenshot(MyApp, "multi_select_scroll.svg", 400, 230);
nothing #hide
```

![Scrollable MultiSelectList](multi_select_scroll.svg)
