using Fugl

function main()
    function MyApp()
        Container(
            IntrinsicColumn([
                    IntrinsicHeight(Container(TextLabel("Separator Lines Demo"))),

                    # Horizontal line demo
                    IntrinsicHeight(Container(TextLabel("Horizontal Line:"))),
                    HLine(end_length=20.0f0),  # Default horizontal line
                    IntrinsicHeight(Container(TextLabel("Thick Red Horizontal Line:"))),
                    HLine(SeparatorStyle(line_width=5.0f0, color=Vec4{Float32}(1.0f0, 0.2f0, 0.2f0, 1.0f0))),

                    # Some content to separate
                    IntrinsicHeight(Container(TextLabel("Content above vertical lines"))),
                    HLine(SeparatorStyle(line_width=2.0f0, color=Vec4{Float32}(0.2f0, 0.2f0, 1.0f0, 1.0f0)), -20.0f0),  # Blue line
                ],
                spacing=10.0f0)
        )
    end

    Fugl.run(MyApp, title="Separator Lines Demo", window_width_points=600, window_height_points=400)
end

main()
