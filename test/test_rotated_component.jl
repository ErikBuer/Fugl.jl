#!/usr/bin/env julia

using Fugl

function test_rotated_component()
    function MyApp()
        Container(
            Padding(Column([
                    TextLabel("Normal Text"),
                    Rotate(TextLabel("90° Rotated Text"), rotation_degrees=90.0f0),
                    Rotate(TextLabel("45° Rotated Text"), rotation_degrees=45.0f0),
                    Rotate(
                        Container(
                            Column([
                                TextLabel("Multi-line"),
                                TextLabel("Rotated Container")
                            ]),
                            style=ContainerStyle(
                                background_color=Vec4{Float32}(0.2f0, 0.4f0, 0.6f0, 1.0f0),
                                padding=10.0f0
                            )
                        ),
                        rotation_degrees=30.0f0
                    )
                ], spacing=30.0), 20.0f0)
        )
    end

    Fugl.run(MyApp, title="Rotated Component Test", window_width_points=600, window_height_points=500)
end

test_rotated_component()
