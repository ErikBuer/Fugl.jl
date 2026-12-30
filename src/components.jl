include("components/common/utilities.jl")
include("components/common/ScratchPool.jl")
include("components/common/gl_resources.jl")
include("components/common/quad_stream.jl")
include("components/common/flat_batch.jl")
include("components/common/custom_draw.jl")
export custom_draw, CustomDrawArea, flush_draws!
export retire!, with_vao, RETIRE_IMMEDIATELY
include("components/common/draw.jl")
include("components/common/render_cache.jl")
export Rectangle

include("components/common/enum_utils.jl")
include("components/common/LinePattern.jl")
export LinePattern, SOLID, DASH, DOT, DASHDOT
include("components/common/LineCap.jl")
export LineCap, BUTT_CAP, SQUARE_CAP, ROUND_CAP

include("components/common/line_draw.jl")
export draw_simple_line, draw_line, draw_lines, SimpleLine

include("components/Empty.jl")
export Empty

include("components/CustomDraw.jl")
export CustomDraw

include("components/Focus.jl")
export Focus

include("components/fixed_sizes/FixedSize.jl")
include("components/fixed_sizes/FixedWidth.jl")
include("components/fixed_sizes/FixedHeight.jl")
export FixedSize, FixedWidth, FixedHeight

include("components/AlignVertical.jl")
export AlignVertical, AlignTop, AlignMiddle, AlignBottom

include("components/AlignHorizontal.jl")
export AlignHorizontal, AlignLeft, AlignCenter, AlignRight

include("components/Padding.jl")
export Padding

include("components/Outset.jl")
export Outset

include("components/IntrinsicSize.jl")
export IntrinsicSize

include("components/IntrinsicHeight.jl")
export IntrinsicHeight

include("components/IntrinsicWidth.jl")
export IntrinsicWidth

include("components/FlexibleWidth.jl")
export FlexibleWidth

include("components/FlexibleHeight.jl")
export FlexibleHeight

include("components/FlexibleSize.jl")
export FlexibleSize

include("components/Rotate.jl")
export Rotate

include("components/Row.jl")
export Row

include("components/Column.jl")
export Column

include("components/IntrinsicColumn.jl")
export IntrinsicColumn

include("components/IntrinsicRow.jl")
export IntrinsicRow

include("components/container/BaseContainer.jl")
include("components/container/Container.jl")
export BaseContainer, Container, ContainerStyle, CornerRadii

include("components/KeyListener.jl")
export KeyListener, KeyBinding

include("components/DropArea.jl")
export DropArea

include("components/slider/HorizontalSlider.jl")
include("components/slider/VerticalSlider.jl")
include("components/slider/RotarySlider.jl")
export HorizontalSlider, VerticalSlider, SliderState, SliderStyle
export RotarySlider, RotarySliderState, RotarySliderStyle

include("components/text/Text.jl")
export TextLabel, TextStyle
export DEFAULT_FONT_PATH, load_default_font!, get_default_font, get_font_by_path, get_font_by_name, get_font

include("components/text_editor/TextBox.jl")
export TextBox, TextBoxStyle, control_height
export EditorState
export CompletionSource, CompletionItem, CompletionMenuStyle, LatexCompletion
export SpellChecker, WordListSpellChecker, SpellingCompletion

include("components/text_editor/CodeEditor.jl")
export CodeEditor, CodeEditorStyle

include("components/image/Image.jl")
export Image

# After the editor: a Markdown code block is drawn with its style and its syntax highlighting.
# After the image: a Markdown image is a picture, a `RasterPicture` or an `SvgPicture`.
# Before Markdown: `$…$` in a document is a formula.
include("components/text/Formula.jl")
export Formula, FormulaStyle

include("components/text/Markdown.jl")
include("components/text/markdown_selection.jl")
export Markdown, MarkdownStyle, MarkdownSelection

# After Markdown: a label's formulas are found by Markdown's rules.
include("components/text/MathLabel.jl")
export MathLabel, draw_label_anchored

# Export the unified style structure
export TextEditorStyle

include("components/Tabs.jl")
export Tabs, TabsView, TabsStyle, TabStyle

export clear_texture_cache!

include("components/CheckBox.jl")
export CheckBox, CheckBoxStyle, CheckBoxView

include("components/Spinner.jl")
export Spinner, SpinnerView, DotsSpinner, DotsLongSpinner, ArrowsSpinner, BarsSpinner, CircleSpinner

include("components/CursorSpinner.jl")
export CursorSpinner, CursorSpinnerView
export DEFAULT_SPINNER_SYMBOLS, DOTS_SPINNER, DOTS_SPINNER_LONG, ARROWS_SPINNER, BARS_SPINNER, CIRCLE_SPINNER

include("components/separator_line/HorizontalLine.jl")
include("components/separator_line/VerticalLine.jl")
export HorizontalLineView, VerticalLineView, HLine, VLine, SeparatorStyle

include("components/scroll_area/ScrollArea.jl")
export VerticalScrollState, HorizontalScrollState, VerticalScrollArea, HorizontalScrollArea, ScrollAreaStyle

include("components/floating_menu/floating_menu.jl")
export FloatingMenuState, FloatingMenuStyle
export draw_floating_menu, floating_menu_geometry, floating_menu_height, floating_menu_row_capacity
export floating_menu_visible_range, floating_menu_item_at, floating_menu_contains, floating_menu_max_scroll, step_floating_menu_scroll
export floating_menu_press_item, floating_menu_release_item
export FLOATING_MENU_Z_BUMP

include("components/SplitContainer.jl")
export HorizontalSplitContainer, VerticalSplitContainer, SplitContainerState, SplitContainerStyle

include("components/table/Table.jl")
export Table, TableStyle, TableState

include("composite_components/buttons.jl")
export TextButton, IconButton

include("composite_components/FormattedTextField.jl")
export FormattedTextField

include("composite_components/NumberField.jl")
export NumberField

include("composite_components/TextField.jl")
export TextField

include("composite_components/tooltip/Tooltip.jl")
export Tooltip, TooltipState, TooltipStyle

include("composite_components/dropdown/Dropdown.jl")
export Dropdown, DropdownState, DropdownStyle

include("composite_components/Card.jl")
export Card

include("composite_components/MultiSelectList.jl")
export MultiSelectList, MultiSelectState, MultiSelectListStyle

include("composite_components/modal/Modal.jl")
export Modal, ModalState, ModalStyle

include("composite_components/dialog/Dialog.jl")
export Dialog, DialogState, DialogStyle, DialogGesture, dialog_at_default_size

include("composite_components/popover/Popover.jl")
export Popover, PopoverState, PopoverStyle

include("composite_components/color_picker/ColorPicker.jl")
export ColorPicker, ColorPickerView, ColorPickerState, ColorPickerStyle
export hsv_to_rgb, rgb_to_hsv, color_from_hsv, hsv_from_color, color_to_hex, color_from_hex
export current_color

include("composite_components/color_picker/ColorField.jl")
export ColorField, ColorFieldView, ColorFieldState, ColorFieldStyle

include("composite_components/context_menu/ContextMenu.jl")
export ContextMenu, ContextMenuState

include("composite_components/popup_menu/PopupMenu.jl")
export PopupMenu, PopupMenuState, open_popup_menu

include("components/AtlasDebug.jl")

include("composite_components/plot/Plot.jl")
export Plot, PlotView, PlotStyle
export AbstractTickFormat, NumericTickFormat, UnitTickFormat, NUMERIC_TICKS, PiTicks, TurnTicks, NegatedTickFormat, LogTickFormat
export PlotState, reset_plot_view_bounds, calculate_bounds_from_elements
export LinePlotElement, ScatterPlotElement, StemPlotElement, HeatmapElement
export XAreaElement, YAreaElement, PlotTextElement, BusPlotElement, RectanglesPlotElement, MeshPlotElement, VectorPlotElement
export AbstractPlotElement
export toggle_mute, toggle_hover
export MarkerType, CIRCLE, TRIANGLE, RECTANGLE, CROSS
export SimpleLine, draw_line, draw_lines, draw_simple_line
export TriangleMesh, draw_triangle_mesh, add_triangle!, add_quad!, add_segment!
export VerticalColorbar, HorizontalColorbar
export Legend

include("composite_components/polar_plot/PolarPlot.jl")
export PolarPlot, PolarPlotView, PolarStyle, PolarState, reset_polar_view
export PolarLine, PolarScatter, PolarStem
export AbstractPolarElement

include("composite_components/plot3/Plot3.jl")
# A flat map in a `Plot`, from the globe's tiles — after the 3D plot, whose tile machinery it uses.
include("composite_components/map/map_tiles_element.jl")
# Calls on an element known only as `AbstractPlotElement` — after every element type.
include("composite_components/plot/plot_element_types.jl")
export Plot3, Plot3View, Plot3Style, Plot3State, SurfaceElement
# The axes that make a `Plot3` a box, spherical or cylindrical plot, and the wrappers for the last two.
export AbstractAxes3, AbstractAxes3Style, AbstractRadialAxes3
export BoxAxes, BoxAxesStyle, scene_axes_style
export SphericalAxes, SphericalAxesStyle, SphericalPlot, spherical_state, spherical_style
export CylindricalAxes, CylindricalAxesStyle, CylindricalPlot, cylindrical_state, cylindrical_style
export PLOT3_FULL_THETA, PLOT3_FULL_PHI, PLOT3_COORDINATES
export resolve_plot3_axes, reset_plot3_axes, plot3_axes_gesture, plot3_radial_limits, plot3_ring_levels
export fit_pattern_projection, plot3_angular_extent
# A 3D plot draws any of these, sorted against each other in one pass — see `plot3_element.jl`.
export AbstractPlot3Element, Scatter3Element, Vector3Element, Line3Element, Mesh3Element, GlobeElement
export equirectangular_cells, globe_surface_point
export GlobeTileSet, GlobeTileKey, globe_tile_path, globe_tile_grid, globe_tile_span, globe_tile_level
export AbstractPlot3Layer, collect_plot3_layers!, build_surface_draws
# Placing things in the scene, and the camera-independent geometry the GPU draws.
export Frame3, IDENTITY_FRAME, frame_point, frame_direction
export PLOT3_VECTOR_TRIANGLE_BUDGET, decimate_plot3_geometry
export Plot3Geometry, plot3_geometry, has_plot3_geometry, push_plot3_triangle!, push_plot3_edge!
export MapTilesElement
export Plot3Primitive, collect_plot3_primitives!, plot3_value_range
export AbstractPlot3Primitive, Plot3Quad, Plot3Triangle, Plot3Segment, Plot3Disc
export SurfaceProjection, fit_surface_projection, surface_project, surface_depth
export SURFACE_MAX_ELEVATION, SURFACE_DEFAULT_MAX_CELLS
export surface_view_axes, surface_sample_indices, surface_value_range, surface_axis_ranges
export surface_equal_axis_ranges, push_plot3_line!
export surface_drag_rotation, begin_surface_drag, end_surface_drag
export SurfaceDragAnchor, SURFACE_DRAG_TURN
export surface_navigation, surface_navigation_released, surface_pan, surface_zoom_at
export fit_surface_view, surface_standard_view, SURFACE_STANDARD_VIEWS, surface_targeted

# Radiation patterns, drawn by any `Plot3` — a `SphericalPlot` above all.
export PatternElement, PATTERN_RADIUS, PATTERN_DEFAULT_MAX_CELLS
export pattern_radius, pattern_direction, pattern_cube_point, pattern_sample_angles, pattern_limits

include("composite_components/smith_plot/smith_plot.jl")
export SmithPlot, SmithPlotView, SmithStyle, SmithState, SmithTrace, reset_smith_view, smith_view_is_zoomed
export SmithTraceFromImpedance, SmithTraceFromNormalizedImpedance, SmithTraceFromNormalizedAdmittance

include("composite_components/tree/Tree.jl")
export Tree, TreeNode, TreeStyle, TreeState

include("composite_components/file_explorer/FileExplorer.jl")
export FileExplorer, FileExplorerView, FileExplorerState, FileExplorerStyle

include("composite_components/pill/Pill.jl")
include("composite_components/pill/Pills.jl")
export Pill, Pill
