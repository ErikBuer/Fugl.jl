using Fugl
using Fugl: Table, TableStyle, TextStyle

# The docs examples' palette, so this demo looks like the docs.
include(joinpath(@__DIR__, "..", "docs", "src", "palette.jl"))
using .DocsPalette

function test_table_clipping()

    function MyApp()
        # Create sample data with text of varying lengths
        headers = ["Short", "Medium Length Header", "Very Very Long Header Name"]
        data = [
            ["OK", "This is medium length text", "This is an extremely long piece of text that should definitely be clipped with ellipsis to show truncation"],
            ["Hi", "Moderate text here", "Another very long string of text that exceeds the available space in the cell"],
            ["Yes", "Some text content", "Yet another long text example that demonstrates character-level clipping with dots"]
        ]

        # Create table with no wrapping (clipping mode)
        clipping_style = demo_table(
            max_wrapped_rows=0,  # No wrapping - clip with ellipsis
            cell_height=30.0f0,
            cell_padding=8.0f0,
            show_grid=true
        )

        # Create table with 2-row wrapping and clipping
        wrapping_style = demo_table(
            max_wrapped_rows=2,  # Allow 2 rows, then clip
            cell_height=50.0f0,  # Taller for wrapped text
            cell_padding=8.0f0,
            show_grid=true
        )

        # Create layout with both examples, each in a card
        Container(
            IntrinsicColumn([
                    Card("Character-level clipping with ellipsis (max_wrapped_rows=0)",
                        IntrinsicHeight(Table(headers, data, style=clipping_style)),
                        style=demo_card(), title_style=demo_title()),
                    Card("Word wrapping with final line clipping (max_wrapped_rows=2)",
                        IntrinsicHeight(Table(headers, data, style=wrapping_style)),
                        style=demo_card(), title_style=demo_title()),
                ], spacing=20.0f0),
            style=demo_page()
        )
    end

    Fugl.run(MyApp, title="Table Text Clipping Demo", window_width_points=900, window_height_points=600)
end

test_table_clipping()
