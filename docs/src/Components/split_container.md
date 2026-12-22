# SplitContainer

Split containers allow you to create resizable panels that users can adjust by dragging a handle between them. Fugl.jl provides both horizontal and vertical split containers with external state management for a clean, functional UI paradigm.

The `SplitContainerState` struct holds the split position and interaction state, while the `on_state_change` callback updates the external state reference when users drag the handle.

The `SplitContainerStyle` struct encapsulates visual appearance settings like handle thickness, colors, and minimum panel sizes, making it easy to create reusable style configurations across your application.

``` @example SplitContainerExample
using Fugl
using Fugl: SplitContainerState, SplitContainerStyle
using Main.DocsPalette

function MyApp()
    # Create state refs for split containers
    horizontal_split_state = Ref(SplitContainerState(split_position=0.3f0))  # Start with 30% for left panel
    vertical_split_state = Ref(SplitContainerState(split_position=0.4f0))    # Start with 40% for top panel

    # Create some simple content for the splits
    left_content = Container(
        TextLabel("Click and drag the bar to resize!", style=demo_text()), style=demo_page()
    )

    right_content = Container(
        TextLabel("This side can be resized by dragging the splitter handle.", style=demo_text()), style=demo_page()
    )

    # Create horizontal split container - recreated each frame with current state
    horizontal_split = HorizontalSplitContainer(
        left_content,
        right_content,
        style=demo_split(),
        state=horizontal_split_state[],
        on_state_change=(new_state) -> horizontal_split_state[] = new_state
    )

    # Create some content for vertical split
    top_content = Container(
        TextLabel("This demonstrates vertical splitting", style=demo_text()), style=demo_page()
    )

    # Create main vertical split with horizontal split in bottom - recreated each frame with current state
    main_split = VerticalSplitContainer(
        top_content,
        horizontal_split,
        style=demo_split(),
        state=vertical_split_state[],
        on_state_change=(new_state) -> vertical_split_state[] = new_state
    )

    return main_split
end

screenshot(MyApp, "split_containers.svg", 812, 600);
nothing #hide
```

![Split container example](split_containers.svg)
