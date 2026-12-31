module DocsPalette

using Fugl
using Fugl: Vec4f, TextStyle, ContainerStyle, TextBoxStyle, CodeEditorStyle, CheckBoxStyle,
    DropdownStyle, SliderStyle, TableStyle, TreeStyle, TabStyle, TabsStyle, MultiSelectListStyle,
    ScrollAreaStyle, SplitContainerStyle, SeparatorStyle, TooltipStyle, PopoverStyle, ModalStyle,
    DialogStyle, FloatingMenuStyle, FileExplorerStyle, ColorPickerStyle, ColorFieldStyle,
    MarkdownStyle, PlotStyle, PolarStyle, SmithStyle, Plot3Style, BoxAxesStyle, spherical_style, cylindrical_style

export BACKGROUND, SURFACE, RAISED, BORDER, TEXT, MUTED, PRIMARY, PRIMARY_LIGHT, ACTIVE, SECONDARY, SUCCESS, DANGER,
    TRACE_COLORS, with_alpha,
    demo_text, demo_title, demo_muted_text,
    demo_page, demo_card, demo_button, demo_button_hover, demo_button_pressed, demo_button_disabled,
    demo_text_field, demo_code_editor, demo_checkbox, demo_dropdown, demo_slider, demo_table,
    demo_tree, demo_tab, demo_selected_tab, demo_tabs, demo_multi_select, demo_scroll_area,
    demo_split, demo_separator, demo_tooltip, demo_popover, demo_modal, demo_dialog, demo_menu,
    demo_file_explorer, demo_color_picker, demo_color_field, demo_markdown,
    demo_plot_style, demo_polar_style, demo_smith_style, demo_plot3_style, demo_spherical_style, demo_cylindrical_style

rgb(hex::UInt32) = Vec4f(((hex >> 16) & 0xff) / 255, ((hex >> 8) & 0xff) / 255, (hex & 0xff) / 255, 1.0)
with_alpha(color::Vec4f, alpha::Real) = Vec4f(color[1], color[2], color[3], alpha)

const BACKGROUND = rgb(0x141414)
const SURFACE = rgb(0x262626)       # Cards, panels
const RAISED = rgb(0x333333)        # Fields, buttons, hovered rows
const BORDER = rgb(0x666666)
const TEXT = rgb(0xE6E6E6)
const MUTED = rgb(0xB3B3B3)
const PRIMARY = rgb(0x6699CC)       # The accent
const PRIMARY_LIGHT = rgb(0x99B3CC)
const ACTIVE = rgb(0x4D99FF)        # Something being pressed or dragged
const SECONDARY = rgb(0xCC9966)
const SUCCESS = rgb(0x66CC99)
const DANGER = rgb(0xCC6666)

const TRACE_COLORS = [PRIMARY, SECONDARY, SUCCESS, DANGER]

const CLEAR = Vec4f(0, 0, 0, 0)
const SHADOW = Vec4f(0, 0, 0, 0.4)

demo_text(; kw...) = TextStyle(; color=TEXT, kw...)
demo_title(; kw...) = TextStyle(; size_points=16, color=TEXT, kw...)
demo_muted_text(; kw...) = TextStyle(; color=MUTED, kw...)

demo_page(; kw...) = ContainerStyle(; background_color=BACKGROUND, border_color=with_alpha(BORDER, 0.6f0),
    border_width=1.0f0, corner_radius=8.0f0,
    padding=20.0f0, kw...)
demo_card(; kw...) = ContainerStyle(; background_color=SURFACE, border_color=BORDER, border_width=1.0f0,
    corner_radius=8.0f0, padding=15.0f0, kw...)

demo_button(; kw...) = ContainerStyle(; background_color=RAISED, border_color=BORDER, border_width=1.0f0,
    corner_radius=6.0f0, padding=10.0f0, kw...)
demo_button_hover(; kw...) = demo_button(; background_color=rgb(0x404040), border_color=PRIMARY_LIGHT, kw...)
demo_button_pressed(; kw...) = demo_button(; background_color=rgb(0x33404D), border_color=ACTIVE, kw...)
demo_button_disabled(; kw...) = demo_button(; background_color=rgb(0x2D2D2D), border_color=RAISED, kw...)

demo_text_field(; kw...) = TextBoxStyle(; text_style=demo_text(), background_color_focused=RAISED,
    background_color_unfocused=RAISED, border_color=BORDER, border_color_focused=PRIMARY,
    border_width=1.0f0, cursor_color=TEXT, selection_color=with_alpha(PRIMARY, 0.6f0),
    line_highlight_color=Vec4f(1, 1, 1, 0.06), kw...)
demo_code_editor(; kw...) = CodeEditorStyle(; background_color_focused=RAISED,
    background_color_unfocused=RAISED, border_color=BORDER, border_color_focused=PRIMARY_LIGHT,
    selection_color=with_alpha(PRIMARY, 0.6f0), kw...)

demo_checkbox(; kw...) = CheckBoxStyle(; background_color=RAISED, background_color_checked=PRIMARY,
    border_color=BORDER, check_color=TEXT, label_style=demo_text(), kw...)
demo_dropdown(; kw...) = DropdownStyle(; text_style=demo_text(), background_color=RAISED,
    background_color_hover=BORDER, background_color_open=RAISED, border_color=BORDER,
    arrow_color=MUTED, tooltip_style=demo_tooltip(), kw...)
demo_slider(; kw...) = SliderStyle(; background_color=RAISED, handle_color=PRIMARY_LIGHT,
    border_color=BORDER, border_width=1.0f0, radius=4.0f0, fill_color=with_alpha(PRIMARY, 0.6f0),
    marker_color=with_alpha(MUTED, 0.8f0), kw...)

demo_table(; kw...) = TableStyle(; header_background_color=RAISED, header_text_style=demo_text(),
    cell_background_color=SURFACE, cell_alternate_background_color=SURFACE,
    cell_text_style=demo_text(), grid_color=BORDER, border_color=BORDER, kw...)
demo_tree(; kw...) = TreeStyle(; normal_text=demo_text(), hover_text=demo_text(),
    hover_background=BORDER, selected_text=demo_text(), selected_background=PRIMARY,
    active_text=demo_text(), active_background=PRIMARY, kw...)

demo_tab(; kw...) = TabStyle(; background_color=RAISED, border_color=BORDER,
    text_style=demo_muted_text(size_points=14), kw...)
demo_selected_tab(; kw...) = TabStyle(; background_color=RAISED, border_color=BORDER,
    text_style=TextStyle(size_points=14, color=PRIMARY_LIGHT), kw...)
demo_tabs(; kw...) = TabsStyle(; separator_color=BORDER, kw...)

demo_multi_select(; kw...) = MultiSelectListStyle(; text_style=demo_text(), item_background=RAISED,
    item_hover_color=rgb(0x404040), padding=4.0f0, item_selected_color=PRIMARY, item_selected_hover_color=PRIMARY_LIGHT,
    border_color=BORDER, kw...)
demo_scroll_area(; kw...) = ScrollAreaStyle(; scrollbar_color=BORDER, scrollbar_background_color=RAISED,
    scrollbar_hover_color=PRIMARY, corner_color=SURFACE, kw...)
demo_split(; kw...) = SplitContainerStyle(; handle_color=BORDER, handle_hover_color=PRIMARY, kw...)
demo_separator(; kw...) = SeparatorStyle(; color=BORDER, kw...)

demo_tooltip(; kw...) = TooltipStyle(; text_style=demo_text(), background_color=SURFACE,
    border_color=BORDER, border_width=1.0f0, shadow_color=SHADOW, kw...)
demo_popover(; kw...) = PopoverStyle(; background_color=SURFACE, border_color=BORDER, shadow_color=SHADOW, kw...)
demo_modal(; kw...) = ModalStyle(; background_color=with_alpha(BACKGROUND, 0.7f0), kw...)
demo_dialog(; kw...) = DialogStyle(; overlay_color=with_alpha(BACKGROUND, 0.6f0),
    frame=demo_card(padding=10.0f0), title_style=demo_title(), separator_color=BORDER,
    close_glyph_color=PRIMARY_LIGHT, close_hover_background=BORDER, kw...)
demo_menu(; kw...) = FloatingMenuStyle(; text_style=demo_text(), background_color=SURFACE,
    border_color=BORDER,
    hover_style=ContainerStyle(background_color=BORDER, border_color=CLEAR, border_width=0.0f0,
        padding=6.0f0, corner_radius=0.0f0), kw...)
demo_file_explorer(; kw...) = FileExplorerStyle(; background_color=SURFACE, normal_style=demo_text(),
    selected_style=demo_text(), dir_color=PRIMARY_LIGHT, selected_bg=PRIMARY, hover_bg=BORDER, kw...)

demo_color_picker(; kw...) = ColorPickerStyle(; border_color=BORDER, checker_color_a=BACKGROUND,
    checker_color_b=SURFACE, kw...)
demo_color_field(; kw...) = ColorFieldStyle(; swatch_border_color=BORDER, hex_style=demo_text_field(),
    panel_background_color=SURFACE, panel_border_color=BORDER, kw...)

function demo_markdown(; kw...)
    code = demo_code_editor(text_style=TextStyle(size_points=12.6f0), border_width=1.0f0,
        corner_radius=4.0f0, padding=8.0f0)
    return MarkdownStyle(; normal=demo_text(), code_block=code,
        inline_code=demo_muted_text(size_points=12), link_color=PRIMARY_LIGHT,
        link_card=demo_card(padding=10.0f0), kw...)
end

demo_plot_style(; kw...) = PlotStyle(; background_color=SURFACE, grid_color=RAISED,
    axis_color=MUTED, kw...)
demo_polar_style(; kw...) = PolarStyle(; background_color=SURFACE, radial_grid_color=RAISED,
    angular_grid_color=RAISED, outer_circle_color=MUTED, label_color=TEXT,
    radial_tick_color=MUTED, angular_tick_color=MUTED, kw...)
demo_smith_style(; kw...) = SmithStyle(; background_color=SURFACE, grid_color=RAISED, axis_color=MUTED,
    outer_circle_color=MUTED, trace_color=SECONDARY, label_color=TEXT, marker_fill_color=SECONDARY,
    marker_border_color=TEXT, kw...)
# A box-axes 3D plot; the keywords are the box's look (`BoxAxesStyle`: axis names, panes).
demo_plot3_style(; kw...) = Plot3Style(; background_color=SURFACE, mesh_color=with_alpha(BACKGROUND, 0.5f0),
    label_color=TEXT, axes_style=BoxAxesStyle(; pane_color=RAISED, grid_color=BORDER, axis_color=MUTED, kw...))
demo_spherical_style(; kw...) = spherical_style(; background_color=SURFACE, shell_color=BORDER, ring_color=PRIMARY,
    spoke_color=MUTED, mesh_color=with_alpha(BACKGROUND, 0.4f0), label_color=TEXT, kw...)
demo_cylindrical_style(; kw...) = cylindrical_style(; background_color=SURFACE, shell_color=BORDER,
    ring_color=PRIMARY, spoke_color=MUTED, axis_color=MUTED, mesh_color=with_alpha(BACKGROUND, 0.4f0),
    label_color=TEXT, kw...)

end
