using Fugl

function main()
    selected_tab = Ref(1)

    function MyApp()
        Tabs(
            [
                ("First", Fugl.TextLabel("Content of first tab")),
                ("Second", Fugl.TextLabel("Content of second tab")),
                ("Third", Fugl.TextLabel("Content of third tab"))
            ];
            selected_index=selected_tab[],
            on_tab_change=(index) -> selected_tab[] = index
        )
    end

    Fugl.run(MyApp; title="Simple Tabs", window_width_points=600, window_height_points=400)
end

main()
