using Fugl

function simple_measure_test()
    # Test texts of different lengths
    texts = [
        TextLabel("Short"),
        TextLabel("Medium text"),
        TextLabel("This is a longer text that will wrap when constrained")
    ]

    # Test Column
    column = Padding(Column(texts, spacing=8.0f0), 10.0f0)

    # Test Row  
    row = Padding(Row(texts, spacing=12.0f0), 10.0f0)


    # Visual demonstration
    Padding(Column([
            Card("Column with IntrinsicSize", IntrinsicSize(column)),
            Card("Row with IntrinsicSize", IntrinsicSize(row)),
            TextLabel("See console for measurement details",
                style=TextStyle(size_points=12, color=Vec4f(0.6, 0.6, 0.6, 1.0)))
        ], spacing=15.0f0), 20.0f0)
end


Fugl.run(simple_measure_test,
    title="Measure Width/Height Test",
    window_width_points=800,
    window_height_points=600
)

