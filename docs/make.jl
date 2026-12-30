using Documenter

# `make_local.jl` sets this; it only changes what the build assumes about its surroundings, never
# which Fugl is documented.
const LOCAL = get(ENV, "LOCAL", "false") == "true"

using Fugl

LOCAL || (ENV["GKSwstype"] = "100")

# The examples' palette, shown on palette.md; each example says `using Main.DocsPalette`.
include(joinpath(@__DIR__, "src", "palette.jl"))

DocMeta.setdocmeta!(Fugl, :DocTestSetup, :(using Fugl); recursive=true)


makedocs(
    modules=[Fugl],
    # Internal submodules: their docstrings are for the source, not the manual.
    checkdocs_ignored_modules=[Fugl.GL, Fugl.SVG, Fugl.Math, Fugl.FreeType, Fugl.FreeType.Abstraction, Fugl.GLFW, Fugl.Geometry, Fugl.XML, Fugl.AppLog],
    format=Documenter.HTML(
        size_threshold=1024 * 1024,
        size_threshold_warn=1024 * 1024,
        # Every docstring of the package on one page, which grows with the package.
        size_threshold_ignore=["api_reference.md"],
    ),
    sitename="Fugl.jl",
    pages=Any[
        "index.md",
        "running_apps.md",
        "palette.md",
        "highlights.md",
        "Components"=>Any[
            "Components/container.md",
            "Components/card.md",
            "Components/modal.md",
            "Components/dialog.md",
            "Components/tabs.md",
            "Components/row_col.md",
            "Components/align.md",
            "Components/padding.md",
            "Components/outset.md",
            "Components/sizing.md",
            "Components/scroll_area.md",
            "Components/split_container.md",
            "Components/Rotate.md",
            "Components/vline_hline.md",
            "Components/text.md",
            "Components/markdown.md",
            "Components/formula.md",
            "Components/text_box.md",
            "Components/code_editor.md",
            "Components/text_field.md",
            "Components/formatted_textfield.md",
            "Components/number_field.md",
            "Components/text_button.md",
            "Components/icon_button.md",
            "Components/tooltip.md",
            "Components/popover.md",
            "Components/dropdown.md",
            "Components/context_menu.md",
            "Components/popup_menu.md",
            "Components/checkbox.md",
            "Components/color_picker.md",
            "Components/pill.md",
            "Components/multi_select_list.md",
            "Components/spinner.md",
            "Components/slider.md",
            "Components/keylistener.md",
            "Components/focus.md",
            "Components/drop_area.md",
            "Components/image.md",
            "Components/table.md",
            "Components/tree.md",
            "Components/file_explorer.md",
            "Plot"=>Any[
                "Cartesian"=>Any[
                    "Components/plot/cartesian/line_plot.md",
                    "Components/plot/cartesian/stem_plot.md",
                    "Components/plot/cartesian/scatter_plot.md",
                    "Components/plot/cartesian/heatmap.md",
                    "Components/plot/cartesian/colorbar.md",
                    "Components/plot/cartesian/area_elements.md",
                    "Components/plot/cartesian/rectangles.md",
                    "Components/plot/cartesian/mesh.md",
                    "Components/plot/cartesian/vectors.md",
                    "Components/plot/cartesian/bus_plot.md",
                    "Components/plot/cartesian/text_annotation.md",
                    "Components/plot/cartesian/plot_style.md",
                    "Components/plot/cartesian/legend.md",
                    "Components/plot/cartesian/legend_interactive.md",],
                "Polar"=>Any[
                    "Components/plot/polar/polar_plot.md",
                    "Components/plot/polar/polar_scatter.md",
                    "Components/plot/polar/polar_stem.md",
                    "Components/plot/polar/polar_legend.md",
                    "Components/plot/polar/polar_legend_interactive.md",
                ],
                "Smith"=>Any[
                    "Components/plot/smith_plot.md",
                ],
                "3D"=>Any[
                    "Components/plot/plot3/plot3.md",
                    "Components/plot/plot3/plot3_elements.md",
                    "Components/plot/plot3/spherical_plot.md",
                    "Components/plot/plot3/cylindrical_plot.md",
                ],
            ],
        ],
        "exporting.md",
        "adding_shaders.md",
        "interaction.md",
        "animation.md",
        "api_reference.md",
    ],
    doctest=true,
)

deploydocs(
    repo="github.com/ErikBuer/Fugl.jl.git",
    push_preview=true,
)