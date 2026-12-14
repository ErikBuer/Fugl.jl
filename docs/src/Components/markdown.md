# Markdown

````@example Markdown
using Fugl
using Main.DocsPalette

text = """
# Heading

A paragraph with **bold**, *italic* and `inline code`.

- A list
- of items

```julia
f(x) = 2x + 1
```
"""

function MyApp()
    Container(Markdown(text; style=demo_markdown()), style=demo_page())
end

screenshot(MyApp, "markdown.svg", 500, 360);
nothing #hide
````

![Markdown](markdown.svg)
