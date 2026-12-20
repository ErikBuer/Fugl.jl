"""
    Card(title, content; style=ContainerStyle(), title_style=TextStyle(), title_align=:left)

A title over a line over `content`, in a styled container. `title` is a string, drawn as `Text` in
`title_style`, or any view — `Card(MathLabel(raw"Gain \$|H(j\\omega)|^2\$"; style), content)` for a
formula, a `Row` for an icon beside the name. `title_style` and `title_align` apply only to a string.
"""
function Card(title::AbstractString="", content::AbstractView=EmptyView(); style=ContainerStyle(), title_style=TextStyle(), title_align=:left)
    return Card(Text(title; style=title_style, horizontal_align=title_align, wrap_text=false), content; style)
end

function Card(title::AbstractView, content::AbstractView=EmptyView(); style=ContainerStyle(), kwargs...)
    cardContents = IntrinsicColumn([
            IntrinsicHeight(title),
            HLine(
                end_length=style.padding - style.border_width,
                style=SeparatorStyle(line_width=1.0f0, color=style.border_color)
            ),
            content
        ], spacing=5.0f0
    )

    return BaseContainer(
        cardContents;
        style=style
    )
end
