# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Fugl.jl is a functional (immediate-mode style) GUI library for Julia built directly on OpenGL (ModernGL, GLFW). It targets engineering applications with real-time performance and a short distance from component to shader.

## Commands

```bash
# Run the full test suite (CI=true runs only the structural tests + doctests)
julia --project -e 'using Pkg; Pkg.test()'

# Run a single test file
julia --project -e 'using Test, Fugl; include("test/test_view_immutability.jl")'

# Run doctests only
julia --project test/doctest.jl

# Build docs locally (fast path; run from project root)
julia --project docs/make_local.jl

# Run an interactive demos (opens a GLFW window)
julia --project test/demo_file.jl
```

CI runs tests headlessly with `xvfb-run` on Julia 1.12 (the minimum in `Project.toml`) and the latest release. Doctests are part of both the test suite and the docs build, so docstring examples in `src/` and code blocks in `docs/src/*.md` must actually run and match their output.

The `test/` directory doubles as a collection of runnable demo scripts (`*_demo.jl`, `*_test.jl`). `runtests.jl` runs the `test_*.jl` files it lists locally; under CI (`CI=true`) only the structural rules (`test_view_immutability.jl`, `test_callback_wrappers.jl`) and the doctests run, unless `FUGL_FULL_TESTS=true`.

## Architecture

### Functional/immutable UI paradigm

The core rule: **all view structs must be immutable**. `test/test_view_immutability.jl` enforces this by reflecting over every `AbstractView` subtype — adding a `mutable struct` view fails CI. State lives outside the view tree (in user-held structs like `EditorState`, `SliderState`, `PlotState`) and is threaded through via constructor arguments and change callbacks (e.g. `on_interaction_state_change`, `on_state_change`). The UI function is re-invoked every frame to rebuild the whole view tree.

### Callbacks are `Callback`s (src/callbacks.jl)

View structs must NOT store callbacks in `::Function` fields (a test enforces this, `test/test_callback_wrappers.jl`). Type them with `VoidCallback`, `StateCallback{S}`, or an explicit `Callback{Nothing,Tuple{...}}`, and coerce constructor input with `wrap_callback` so users keep passing plain closures. **A constructor argument that is only passed on (to `wrap_callback` or another constructor) is typed with a parameter** (`on_change::F=… ) where {F}`): Julia compiles an untyped one for `Function`, and the wrap becomes a run-time dispatch. Where the body is large (`TextField`), wrap at the top of the thin typed method and hand the `Callback`s to an inner function, compiled once; the same test checks every constructor's call. A `Callback` is the callable plus a `@cfunction` pointer compiled for its type when it is built (`callback_pointer`), so the call is static — which is what `juliac --trim` needs; FunctionWrappers.jl, used before, does not trim. Note `cfunction` limits: an argument type must be concrete or a small `Union` of concrete types (`Callback{Nothing,Tuple{Union{Int,Nothing}}}`), which crosses boxed in a `UnionArgument`. Not `Any`: the compiler makes no specialization ahead of time for an abstract argument, so a trimmed build calls the pointer an "unresolved cfunction". **Never keep a `Callback` in a global built at load time**: package and JuliaC images zero `Ptr` fields, and calling it then throws (`null_callback_pointer`). That is why `GL` reaches Fugl's batch flush through a function Fugl extends (`GL.draw_pending`), not a stored callback. Higher-order function *arguments* (e.g. `run`'s `ui_function`, plot `data_to_screen`) legitimately stay `::Function`.

### Hashes are `UInt`, not `UInt64`

Fugl runs on 32-bit systems, where `hash` returns a `UInt32`. Every field, argument and `Dict` key
that holds a hash — content hashes, text hashes, buffer and font keys — is typed `UInt`, the
platform's native width; a `UInt64` slot there is a `MethodError` on x86. Cache *ids*
(`generate_cache_id`, `rand(UInt64)`) are not hashes and stay `UInt64`.

### The log (`src/AppLog/`, `Fugl.AppLog`)

**Fugl never uses a logging macro** (`@warn`, `@error`, `@info`, `@debug`). A macro hands its record to
the global logger through `invokelatest`, which a trimmed program cannot do: it runs past every one and
writes nothing. Fugl writes to its log instead: `log_info(message)`, `log_warning(message[, exception[,
backtrace]])`, `log_error(…)` — the message a `String`, values written into it as strings, an exception
said by `exception_text` (a branch per type, not `showerror`). An entry goes to the in-memory log,
the session's file once the application calls `install_app_log!(path)` (where it goes is the
application's), and `Core.stderr`. `AppLogger` puts the macros' records (Base's, a library's) in the
log too, in a session that is not trimmed. A test asks what was logged with `problems_logged_while(f)`,
not `@test_logs`. The module came from Buer, which imports it from Fugl: keep its API.

### Trimming (`juliac --trim`, TODO.md)

`component_zoo()` builds with `--trim=safe` and no verifier errors, headless and through `screenshot`
(GL, SVG, PDF). Keep it so: the verifier rejects any call left to run-time dispatch, and one
happens whenever an argument's inferred type is not concrete. What causes one, and the fix:

- **An abstract type or a `UnionAll`** (`GL.Texture`, not `GL.Texture{T,2}`) as an argument. For a
  hierarchy Fugl owns, a closed `Union` (≤ 4 members, split at the call: `AnyAxes3`, `AnySvgPaint`,
  `SupportedBackend`) or an isa-branch dispatcher generated from a type list (`Math.as_node_type`,
  `as_plot_element`/`as_plot3_element`) — a new type joins the list. For one the application may
  extend, erase it where the type is known (`AnyView`, `AnyTickFormat`, `AnyCompletionSource`,
  `AnySpellChecker`, `register_code_language!`). Check Buer (`~/repos/ArrayApp.jl`) before closing a
  hierarchy: it defines a tick format and spell checkers of its own.
- **More than four combinations** across a call's `Union` arguments: compile the rest per kind
  behind a function barrier (`render_plot3_content(view, axes::A, …)`).
- **A keyword whose value is a `Union`** (`format=style.x_tick_format`): its `NamedTuple` is not
  concrete and is never split. Pass it positionally (`tick_label_strings(ticks, digits, format)`).
- **A tuple holding a `Union`**, hashed or passed whole: hash those fields one at a time.
- **A `Function` argument a method only passes on** is compiled as `Function`: type it `f::F … where
  {F}` (constructors taking callbacks, `with_*` helpers, `data_to_screen`). Likewise `values...`.
- **`string`/`push!` with ten or more arguments**, or an interpolation of five or more values: pieces.
- **A captured variable assigned twice** is boxed: new names, a `let`, a small mutable struct.
- **A recursion through differently specialised methods** (`Math.layout`): `@noinline` and
  `@nospecialize` on the entry; inside the cycle type every comprehension (`MathBox[…]`).
- **Base paths that do not compile**: `N0f8(::Float32)`/`RGBA{N0f8}(::Float32…)` (build from bytes:
  `rgba_n0f8`), `"x"^n` and `lpad` (`repeat`), `reduce(hcat, …)` over a `Union` array.

CI checks it on every pull request (`.github/workflows/Trim.yml`): `test/trim/zoo_app.jl` renders the
zoo headless and to PNG, SVG and PDF, plus a second view of what reads files (images, `FileExplorer`,
globe, map); it is built in `test/trim`'s environment, run, run again under Julia, and
`test/trim/compare_zoo.jl` compares the two. By hand: `julia --project=test/trim -m JuliaC
--output-exe zoo_app --project test/trim --trim=safe --experimental test/trim/zoo_app.jl` (~1 min),
then the commands in that file's header. **A new component goes into `component_zoo()`** (or, if it
reads files, `zoo_app.jl`'s second view), or nothing checks that it trims.

### The view interface (src/abstract_view.jl)

Every component subtypes `AbstractView` (or `SizedView` for components with intrinsic dimensions) and implements some of:

- `interpret_view(view, x, y, width, height, projection_matrix, cursor_pos, window_size)` — layout + render in one pass
- `detect_click(view, input_state, x, y, width, height, parent_z)` — returns a `ClickResult` whose `action` closure is executed *before* rendering each frame; z-order decides which handler wins
- `measure`, `measure_height(view, available_width)`, `measure_width(view, available_height)`, `preferred_width/height` — intrinsic sizing used by `Intrinsic*` wrappers and alignment components

**Children are `AnyView`s** (`src/any_view.jl`), on the way to `juliac --trim` (TODO.md). A child
stored as `AbstractView` makes every call on it a dynamic dispatch, which trimming cannot compile.
An `AnyView` is the view plus a `ViewTable`: `@cfunction` pointers to the interface above and
`layout_weight`, compiled for the view's type when it is wrapped (`view_table`). Nothing registers;
the table is filled by ordinary dispatch, so a new view only defines methods. Every view that holds
views types the field `AnyView` (or `Vector{AnyView}`) and wraps in its constructor (`any_views`, or
the default constructor's `convert`) — **a new one does too**; `test/test_any_view.jl` asserts they
dispatch nothing at run time. The exception is `Focus`, `FocusView{V}`: it calls what is not in the
table on its child (`detect_click` with `is_focused`, `apply_layout`), and a concrete child keeps that
static. A function a parent calls on an `AnyView` child that is not in the table reaches the
`AbstractView` fallback — add it to the table, or keep the child's type, as `Focus` does. The aligners
still accept only a `SizedView` (`require_sized_child`), which the field no longer checks.

### Frame loop (src/Fugl.jl `run`)

Per frame: GLFW callbacks buffer input into a mutable `InputState`; the loop snapshots it under `OPENGL_LOCK` (`collect_state!`), calls the user's `ui_function()` to build a fresh tree, runs `detect_click` (executing at most one captured action), then `interpret_view` on the whole tree, then overlays. Periodic `GC.gc` and freeze detection are built in.

**A frame is drawn only when something asks for one** (`src/frame_pacing.jl`). Between frames the
loop waits in GLFW — GC-safe, in `EVENT_LOOP_SLICE_S` slices with a `yield()` between them, because
Julia's libuv loop (timers, `sleep`, process pipes) runs only when this thread yields. What wakes it:
the window's callbacks (input, expose, resize, focus, pointer leaving), `request_redraw!()` from any
thread (`@spawn_redrawing` is `Threads.@spawn` that calls it when the task ends), and
`request_redraw_after!(s)` from inside a frame for anything drawn from the clock — a spinner, a hover
delay, an easing. Each wake draws `SETTLE_FRAMES`, since a click's effect shows a frame later; an idle
window still draws every `idle_redraw_interval` (1 s) as a safety net. **Anything that changes on screen
without input must ask** — otherwise it waits for that safety net.

### Animation (`src/Transition.jl`)

A value that moves is a `Transition{T}` in the component's state — `from`, `to`, start, duration,
`Easing` — and where it is now is a function of the clock, so animating changes no state and fires no
callback per frame. `retarget(t, to; duration)` from the action that changes the destination (it starts
from the current value, so an interrupted animation turns around); `transition_value(t)` in layout and
hit testing; `animate!(t)` in `interpret_view`, which also asks for the next frame. All read
`frame_time()`, one time per frame (`begin_frame_time!` sets it, in tests too), never `time()`, so
`detect_click` and drawing agree. Animate a *fraction* where the ends can move meanwhile (`Dialog`'s
`expansion`), the value itself where they cannot (a color). `Easing` is an enum, not a function, so
that it trims.

### Component organization

- `src/components/` — primitives: layout (Row, Column, Align*, Padding, Fixed*/Intrinsic*/Flexible* sizing wrappers), Container/BaseContainer, text, text_editor, table, scroll_area, slider, image, etc. Registered and exported via `src/components.jl` (include order matters — files depend on earlier ones).
- `src/composite_components/` — built from primitives: buttons, TextField, NumberField, dropdown, modal, tooltip, tree, file_explorer, and the plot family (cartesian `plot/`, `polar_plot/`, `smith_plot/`, and `plot3/` — the one 3D plot, `Plot3`, whose axes (`plot3/axes/`) make it a box, spherical or cylindrical plot).
- **A new file for a struct and its methods is named after the struct**, capitals included (`DialogState.jl`, `Transition.jl`); lowercase names are for files of functions. Older `*_state.jl` and `*_style.jl` files keep their names.
- **A one-line control is `control_height(style)` tall** (`text_editor_style.jl`): text size, padding above and below, and a point. `TextField`, `FormattedTextField` and the dropdown's button all measure through it, so controls given the same text size and padding line up in a row; a new one-line control measures through it too, never through its own sum.
- Interactive components follow the Container pattern: a base style plus optional `hover_style`/`pressed_style`/`disabled_style`, selected per-frame from an `InteractionState` (an immutable struct with copy-with-modifications constructors).

### Undo in the text editors (`components/text_editor/text_history.jl`)

`EditorState` carries its own `TextHistory`, so every `TextBox` and `CodeEditor` undoes (Ctrl/Cmd+Z)
and redoes without its owner doing anything. The history is immutable like the rest of the state —
an edit makes a new one, and the vectors are copied only when a step begins. It is recorded in
`apply_editor_action`, which gives every result the history it should have; the actions themselves
build states without one. So code that builds an `EditorState` *outside* the actions must use the
keyword constructor (`EditorState(state; cursor=…)`), which carries the history — the positional one
starts empty. A step is a word typed (its trailing space included), a run of backspaces, or one
newline, paste, cut, tab or word deletion; moving the cursor closes the step.

### Completion in the text editors (`components/text_editor/completion.jl`)

`TextBox`, `TextField` and `CodeEditor` take `completion` (a `CompletionSource`, `nothing` by default):
a menu under the word before the caret of what the source offers for it. Up/Down choose, Tab takes the
entry (one undoable edit), Escape puts the menu away until the next action, every other key is typed as
usual. The chosen entry rides in `EditorState.completion`, which every action resets. A source is one
method, `completion_candidates(source, line, column)` → the word's start column and the entries; the
first is `LatexCompletion` (`\gamma` → γ), whose table is Julia's own REPL table, `include`d from the
standard library when Fugl compiles (REPL is not loaded). A spelling corrector would be a second source.
The menu is an overlay, so it hangs outside the editor and never enters its cached texture; a caller
drawing its own text (Buer's sheet) calls `completion_key` and `draw_completion_menu` itself. LaTeX names
open the menu from three letters after the `\` (`LATEX_COMPLETION_MIN_LETTERS`).
A source answers with the *characters* its entry replaces (`columns`), so a correction can replace a whole
word around the caret; an entry with `on_accept` does that instead of replacing; `CompletionSources` puts
several behind one menu, the first with an answer asked.

**Spelling** (`components/text_editor/spelling.jl`): a `SpellChecker` answers `spelled_correctly`,
`spelling_suggestions` and `learn_word!`; Fugl has none of its own but `WordListSpellChecker` (tests). The
application supplies the system's. Editors take `spelling`: misspelled words get a wavy line in
`style.misspelling_color`, and with the caret *inside* one (not at its end, where it is being typed) the
completion menu offers its suggestions and "Add to dictionary" (`SpellingCompletion`, chained after the
editor's `completion` by `completion_source`). Answers are cached per checker and word (`misspelled`);
learning a word bumps `spelling_generation()`, which is in the editors' cache keys. What is checked is
prose only (`spelling_words`): no single letters, capitals, words touching digits or `_`, LaTeX names,
backtick spans or addresses; a `CodeEditor` skips lines inside a construct (a Markdown fence).

### Mathematics (`src/Math/`, `components/text/Formula.jl`)

The **`Math` submodule** (`Fugl.Math`) is LaTeX math with no views and no font format in it:
`parse_latex` → a tree of `MathNode`s, `layout_math` → a `MathBox` of glyphs, rules and strokes in
**em**, from the left end of the baseline, y down. The parser refuses nothing — an unknown command
is a `MathError` drawn as written in the error colour, a missing `}` closes at the end — because a
formula is redrawn at every keystroke. Layout is TeX's: atom classes and the spacing table
(`MATH_SPACING`, with the Bin→Ord rule), styles display/text/script/scriptscript with cramping,
scripts, fractions and radicals by The TeXbook's rules 15–18. Fonts are reached through `MathFont`
(`glyph_extent`, `has_glyph`, `math_constants`); `ApproximateMathFont` lets the tests run without
FreeType. Letters become Unicode mathematical alphanumerics at layout time (`styled_char`), falling back
to the plain letter where the font has none. **Stretchy pieces are strokes, not glyphs**: radicals,
brackets taller than the font's glyph, accents and horizontal braces are `MathStroke`s, so no font's
OpenType MATH table is needed and the vector backends export them as paths.

Fugl's side (`Formula.jl`): `FuglMathFont` measures each glyph as it is *drawn*, from one rendering
at `REFERENCE_METRIC_SIZE` (`MATH_GLYPH_EXTENTS`) — JuliaMono's unscaled outline metrics put its `∑`
a fifth of an em lower than it is drawn; the extents and layouts are emptied with the glyph atlas;
`formula_layout` caches boxes by (source, font, display) — em-sized, so one serves every size;
`draw_formula` draws glyphs with `draw_text`, bars as rectangles snapped to device pixels, strokes
through `draw_line` (on screen each segment runs half a width into the next, so corners don't notch).
The font is `MATH_FONT_PATH` (`MATH_FONT_CACHE_KEY`); empty, as it is by default, it is the default
font (JuliaMono, whose mathematical alphabets give the italics). One-line labels with formulas —
plot and 3D-box axis names — go through `MathLabel.jl`: `draw_label_anchored` anchors as
`draw_text_anchored` does and hands it a label with no `$…$` untouched, `label_metrics` gives the room
(a plot's axis-title band grows for a tall formula), and the `MathLabel` view is what `Rotate` turns
for the y axis. In
`Markdown`, `$…$` is a `MarkdownSpan` with `math` (Pandoc's rules, so `$5` stays prose; its text keeps
the `$`, which is what a copy gives), and a line holding one grows its row pitch to fit it;
`$$…$$` and ```` ```math ```` are a `MarkdownMathBlock`, centred.

### Dialogs and pointer shapes

`Modal` places a view over another and is dragged by anywhere on it — right for a floating legend.
`Dialog` (`composite_components/dialog/`) is a window: it draws its own frame, title bar, separator
and ✕, and so knows which part is which — the title bar moves it, the ✕ closes it (on release, if
the press began there), each corner or side resizes it with the opposite one fixed, never below its
`min_width`/`min_height` (by default the size it was given). Moves and resizes are anchored to the
press in `DialogState`, not accumulated per frame. A double-click on the title bar sets
`DialogState.maximized`: the dialog fills its parent, its offset and size kept for the way back,
and `expansion` the `Transition` between the two (`DialogStyle.maximize_duration`). `show_title=false` drops the title bar, line and
✕ (the content brings its own close), and the margin around the content moves it instead.

The pointer's shape is a property of the frame (`pointer_shape.jl`): the run loop resets it to the
arrow before `detect_click`, a view calls `request_pointer!(shape)` from its `detect_click` (last
request wins), and the loop hands the result to `glfwSetCursor` only when it changed. A view that
started a drag keeps requesting its shape until release, wherever the pointer is. The names are
`…Pointer`, not `…Cursor`, because "cursor" is the text editor's caret here (`MoveCursor` is an
editor action). Shapes GLFW cannot make fall back through `POINTER_FALLBACKS`.

### One 3D plot, three kinds of axes (`plot3/`)

There is one 3D plot, `Plot3` (`plot3/Plot3.jl`). What kind of plot it is comes from its **axes**,
`Plot3State.axes` (`plot3/axes/`): `BoxAxes` (three ticked axes around a box — the default),
`SphericalAxes` (a shell, rings and spokes whose radius is a scale — a radiation pattern) or
`CylindricalAxes` (a polar plot extruded along z). `SphericalPlot` and `CylindricalPlot` are
`Plot3` with those axes and suitable defaults (`spherical_state`/`spherical_style`, the cylindrical
pair) — nothing else; the scale behaviour belongs to the axes type, so a `Plot3` built with
`SphericalAxes` behaves the same. The 2D/3D names pair up: `Plot`/`Plot3`, `PolarPlot`/`SphericalPlot`.

**The axes are two types.** The axes themselves live in the *state*, because their scale is what the
user zooms (`r_max`), and their look in `Plot3Style.axes_style` (`BoxAxesStyle`,
`SphericalAxesStyle`, `CylindricalAxesStyle`); `plot3_axes_style` falls back to the kind's default
look when the style is for another kind, so switching axes is only a state change. Everything every
kind shares (background, mesh, labels, shading) is on `Plot3Style`.

**The interface** (`axes/axes.jl`) is what `render_plot3_content` calls, in order:
`resolve_plot3_axes` (an auto-scaled radial scale replaced by the data's extent — the elements are
drawn with a state holding the *resolved* axes, so nothing downstream asks "auto or not"),
`plot3_axes_layout` (area less label room, plus whatever the axes rule with, as a layout type of
their own) and `plot3_axes_fit` (the projection at an angle — also the pick-orbit's `refit`),
`draw_plot3_axes_backdrop` (a box's panes), `collect_plot3_axes_primitives!` (decoration sorted *with*
the data — shell, rings, spokes), `draw_plot3_axes_labels`, and in `detect_click`
`plot3_axes_gesture` (before the camera) and `reset_plot3_axes` (double-click). A new kind of axes
defines a layout type and these methods, and joins `AnyAxes3` and `AnyAxes3Style` (the closed
`Union`s `Plot3State.axes` and `Plot3Style.axes_style` are typed by, see "Trimming"); nothing in the
pipeline changes.

**Radial axes share one gesture and one code path** (`axes/radial_axes.jl`, `src/radial_scale.jl`):
`radial_scale_gesture` reads Ctrl/Cmd + scroll as the outer limit and Ctrl/Cmd + Shift + scroll as the
inner one (with Shift, macOS sends a wheel as `scroll_x`, which is read too), and `radial_scale_zoom`
moves the limits — `PolarPlot` calls the same two, so the three plots cannot drift apart. Ctrl/Cmd
because it means the same on macOS and Linux; Alt is taken by Linux window managers. On radial axes
the camera zooms with the wheel and a pinch only.

**Shared by every kind**: `surface_projection.jl` entire (the orthographic camera from
azimuth/elevation, the box fit, `surface_project_cube`, `surface_depth_cube`), `Plot3State` as the
camera, the anchored drag (`surface_drag_rotation`), `surface_facet_shade`, `Plot3Primitive` and
`emit_plot3_primitive!`, and the pipeline — primitives with a depth → one global sort → one
`TriangleMesh` → one draw call on the CPU, `Plot3Geometry` and `draw_plot3_gpu` on screen. The GPU
vertex shader does only the linear per-axis box mapping, and that is enough for every kind: spherical
axes hand it (−1, 1)³ and a cube, so data space is the unit shell; cylindrical axes the unit disc
across and the data's z up. The radial scale is nonlinear in a *value*, so it is applied on the CPU
where a value becomes a point — the pattern's shell (keyed by its limits), a point in
`coords=:spherical` — never in the shader. **One shell builder** (`plot3/pattern_geometry.jl`,
`push_pattern_shell!`) makes a `PatternElement`'s triangles wherever it is drawn: the cull, the colour
of nulls (`pattern_value_color`) and the cut faces live there and only there.

**A 3D plot draws several kinds of thing** (`plot3/plot3_element.jl`). `SurfaceElement` is
one `AbstractPlot3Element` among others — `Scatter3Element` is a cloud of points, `Vector3Element`
a field of arrows, `Line3Element` a curve through points, and `Mesh3Element` a triangle mesh (a
model read from a file), each facet lit by `plot3_facet_shade` and optionally back-face culled.
`GlobeElement` is a planet: an ellipsoid of revolution (latitudes geodetic, `globe_surface_point`)
wrapped in an equirectangular picture cut into a **tile pyramid** (`GlobeTileSet`, `globe_tiles.jl`:
level ℓ is 2^ℓ × 2^(ℓ+1) square tiles, row 0 north, column 0 at 180° W, `L<ℓ>/<row>_<col>.jpg`).
It is the one element that does not go into the shared mesh: on a textured backend it is a **layer**
(`AbstractPlot3Layer`, `collect_plot3_layers!`), drawn in a call of its own: first in the GPU depth
pass, writing a depth per vertex (`GlobeTileBatch.depths`, which the globe shader turns into clip z —
zero on the flat map, which draws without a depth test). The CPU path's `build_surface_draws` still
knows how to slot a layer between the meshes of what is behind and in front, though no backend
there draws one. It asks for the level its on-screen size
needs (`globe_tile_level`) and only the tiles facing the camera and on screen (the projection now
carries its `area`); a tile is read in the background (`globe_texture_draw.jl`, GC-safe) and the
nearest coarser loaded tile stands in, its texture window narrowed to the part covering it
(`globe_tile_window` — chosen by the tile *drawn*, not the one loaded: a day tile finer than the
night set goes sampled the whole night tile, and zoomed in every tile repeated its neighbours). A
tile landing bumps `PLOT_ASYNC_GENERATION`, part of a `Plot3`'s cache key. Textures are
mipmapped, kept up to `GLOBE_MAX_TEXTURES` (level 0 for good) and cleared with the texture cache.
With a `sun` direction the side facing it is the day set lit by it and the far side the `night`
set, across a ±6° twilight (`globe_sunlit_color`, which the fragment shader repeats — change both).
SVG and PDF have no textures, so there it is 1° facets coloured from level 0, each sorted at the
middle of the globe along its line of sight (`globe_chord_middle_depth`: by its own centre a
100 km facet hid an aircraft at 11 km seen at a slant). Buer's `scripts/demos/globe_plot_demo.jl` (run from the
repository root) flies satellites, an aircraft model and beam cones over it, by day and night.

**The flat map is the same tiles in a 2D `Plot`** (`composite_components/map/map_tiles_element.jl`,
`MapTilesElement`): longitude across, latitude up, in degrees, drawn through the globe's texture
cache, shader and stand-ins — level from the plot's points per degree, only the tiles in view, each a
grid of 2° cells so the Sun's angle bends the terminator, 1° cells from level 0 on SVG/PDF. A `Plot`'s
cache key includes `PLOT_ASYNC_GENERATION` for it. Buer's `scripts/demos/flat_map_demo.jl` draws ground tracks over it
from `DSP`'s orbit code. A dashed line or arrow shaft is split into dashes in screen space
by `push_plot3_line!`, each dash a segment at the segment's depth, the rhythm `dash_pattern_runs`'.
An arrow's head is a cone in box space (`vector3_cone!`): back faces culled, the rest at the cone's
centroid depth, so it sorts in front of its shaft coming toward the viewer and behind it going away. A new
kind needs three methods: `get_element_bounds` for its x/y footprint, `plot3_value_range` for its
third axis, and `collect_plot3_primitives!` to contribute projected primitives — and a place in
`PLOT3_ELEMENT_TYPES` (`plot/plot_element_types.jl`; a 2D one in `PLOT2_ELEMENT_TYPES`), or
`as_plot_element` throws on it (see "Trimming"). Anything in a 3D plot's element list that is not an
`AbstractPlot3Element` is ignored rather than misdrawn, and a 3D element in a 2D plot likewise.

Two things about that are load-bearing. **An element never draws itself**: it appends to a shared
list that the plot sorts once, because a scatter drawn after a surface would float in front of
relief it is behind — one list, one sort, one mesh, one draw call is the whole hidden-surface
algorithm. And **the sort is stable** (`sort_plot3_primitives!`, `DEFAULT_STABLE`): a facet's mesh lines are
pushed straight after the fill they outline and carry its exact depth, so an unstable sort would
scatter some edges behind their own fills — an intermittent, camera-angle-dependent flicker.

**What the axes change**, and only this:

- **The cube mapping.** `surface_cube_point` stretches each axis onto its own data range, which is
  right for a height field and wrong for a pattern: three axes of one physical space scaled
  separately turn a sphere into an ellipsoid. `SphericalAxes` are isotropic (`pattern_cube_point`).
  Box axes can be made so too: `BoxAxes(; equal_axes=true)` grows every range to the longest span and
  draws a cube (`surface_equal_axis_ranges`), which is what a scene or arrows in one physical space
  need.
- **Hidden surfaces.** A height field seen from outside its box has an *exact* back-to-front order,
  which is why the CPU path (vector exports) has no depth buffer. A closed shell does not, so the
  pattern **culls back faces first** and sorts what is left. On screen every kind draws its
  geometry depth-buffered (see "Scenes" below), the graticule and arrows in the same pass as screen
  primitives; for opaque facets the two agree.

  The outward direction comes from the **winding**, in the corner order the (θ, φ) loop builds
  them — which is the parametrisation's orientation and so is the same sign everywhere on the
  surface. It is asked of each **triangle**, split along the diagonal the mesh draws, never of the
  cell: a cell pinching into a null is far from planar, its halves can face opposite ways, and
  culling it whole on its diagonals' normal dropped the visible half — the background seen through
  the side of a lobe. Each half is also sorted at its own centre. Deriving it instead from the facet's centre
  ("a star-shaped surface points away from the origin") is true and useless exactly where it
  matters: in a deep null the surface *is* at the origin, its centre is rounding noise, and about
  half the facets between the lobes get culled — which reads as a pattern you can see through, low
  down where the nulls are.
- **A facet is coloured from the corners that have a value.** A true null is `-Inf` — a dipole's
  axis, the space behind a half-space element — and counting one such corner as the floor drags the
  whole facet to the darkest colour the map has, so the ring of facets around a null reads as a dark
  blade rather than as the values actually there. The geometry still pinches to the origin at that
  corner, which is what a null *is*; only the colour must not be invented.
- **A pattern that stops has to be closed.** Where the angular range ends with the value still
  above `r_min` — a measured hemisphere, a truncated scan — the surface is an open shell, and the
  culled inside lets the eye straight through it. `push_pattern_cut_faces!` closes each open
  edge with the face the cut makes: a fan from the origin to the rim, one plane, one normal, one
  shade. Nothing is drawn when the rim has collapsed to the origin, which is the usual case for an
  antenna whose element pattern nulls at the horizon.
- **The graticule.** A box with three ticked axes against a polar shell of meridians, parallels and
  constant-gain rings (or, on cylindrical axes, the wall, floor rings and spokes, and a z axis ticked
  up the wall's silhouette). The rings' segments go into the *same* sorted list as the facets, so the
  pattern occludes the graticule behind it; only the ring labels sit outside the depth order, as
  the surface's tick labels do.
- **The radius is a scale, and the unit is the caller's.** `r = (value − r_min)/(r_max − r_min)`,
  clipped. Nothing in the component is decibels or gain: `PatternElement` holds values,
  `SphericalAxes` hold the limits, `SphericalAxesStyle.label` names the unit — the division `PolarPlot`
  makes with its own `r_min`/`r_max`. (Whether to plot dB or volts per metre is a decision about
  the data: on a linear radius a sidelobe 20 dB down is invisible, which is why antenna work picks
  a dB scale. The component does not pick for you.)
- **The scale lives in the state, not on the element.** It is what the user zooms, it is what two
  patterns on one plot must share to be comparable, and it changes without the data changing. A
  `PatternElement` reads it from `SphericalAxes` unless it gives `r_min`/`r_max` of its own; on any
  other axes it reads its own or its data's extent, `size` world units out (`pattern_limits`) — one
  element, where there used to be a plot's and a "placed" one. Ring
  levels sit on round multiples of `ring_step` rather than stepping down from `r_max`, which is
  what makes absolute units readable: a 14.3 dBi peak gets rings at 10, 0, −10, not 14.3, 4.3,
  −5.7. While `auto_scale` is set the limits follow the data's extent, and the first zoom clears
  it.
- **The scale's gestures are `PolarPlot`'s**, from the one handler: Ctrl/Cmd + scroll moves `r_max`,
  Ctrl/Cmd + Shift + scroll `r_min`, a tenth of the current span per notch, checked before the
  camera's. The axes ride in the same `Plot3State` as the camera, which is what lets one navigation
  implementation move every kind.
- **Part of a sphere is the normal case.** Most arrays and anything over a ground plane are only
  defined over a hemisphere: an element says so in its own `theta_range`/`phi_range`, and the
  axes' `theta_limits`/`phi_limits` restrict the *view* further. The graticule follows whatever
  is shown — half a pattern inside a whole wireframe reads as a pattern with its bottom missing —
  and so does the fit, which measures the drawn patch's projected extent rather than assuming a
  whole ball (`fit_pattern_projection`). Spokes through the centre at `spoke_angles` name the
  principal planes.
- **Coordinates are the element's** (`plot3/coordinates.jl`). `Scatter3Element`, `Line3Element` and
  `Vector3Element` take `coords` — `:cartesian`, `:spherical` (r, θ, φ) or `:cylindrical` (ρ, φ, z);
  an arrow's vector is then in the local basis at its origin. The radius goes through the axes'
  scale when the element's system is the axes' own (`plot3_radial_map`), and is a length otherwise.
  That is why it cannot be a conversion the caller does: a radius in dBi is a *value*, and only the
  plot knows where a value is drawn. Auto-scaling follows those radii too (`plot3_radial_range`).
  Only points are converted; a segment is straight in the world.
- **A pattern wants more facets.** `PATTERN_DEFAULT_MAX_CELLS`, the element's own `max_cells`, is well
  above the surface's cap, because lobes are narrow: at the surface default a main lobe comes out
  with a flat top. Visible, not academic.

### Moving the camera (`plot3/surface_navigation.jl`)

Every 3D plot moves as a CAD program does (Fusion 360's, SolidCraft's bindings), through
`surface_navigation`: left drag or Shift + middle drag orbits, middle drag pans, the wheel, a pinch
and Ctrl/Cmd + scroll zoom about the cursor, a double-click fits; on a macOS trackpad two fingers
pan and Shift + two fingers orbit. Off macOS a trackpad cannot be told from a wheel
(`scroll_precise` is false), so its swipe zooms. **The wheel is taken**: a 3D plot inside a
scrolling page eats the page's wheel while the pointer is over it. Pan and the cursor zoom move
`Plot3State.target` (box space, drawn where the fitted box's middle was — `surface_targeted`
applies it to a fitted projection), and need the scale and axes last drawn with: each plot hands
its projection to `remember_surface_projection!`, keyed by `cache_id`, with the corner it drew at
(zero inside its framebuffer). Drags are anchored (`SurfaceDragAnchor.mode` is `:orbit` or `:pan`),
at the cursor of the first frame the drag is seen, not at the press. **An orbit turns about what is
under the press**: `surface_pick_point` reads one depth back from the plot's cache framebuffer and
undoes the 3D shaders' depth (`−dot(box, view)/PLOT3_DEPTH_RANGE`) into a box point; each frame the
target is set so that point stays where it was on screen (`surface_pivot_target`), which needs the
plot's fit at the new angle — the `refit` it remembered beside its projection. Translucent things
write no depth and are picked through; over nothing, the orbit turns about the target.
`fit_surface_view` and `surface_standard_view` are the same from code.

### Scenes: frames, camera-independent geometry, the GPU path (`plot3/plot3_geometry.jl`, `plot3_gpu_draw.jl`)

A `Plot3` is also a scene. `Frame3` (`frame3.jl`) places things — origin plus rotation, composed
with `*` (`vehicle * mount`), `Frame3(; position, yaw, pitch, roll)` z-up, body x forward. `Mesh3Element`,
`Scatter3Element`, `Line3Element` and `Vector3Element` take a `frame` (an arrow's origin is moved, its
vector only turned — `vector3_origin`/`vector3_tip`; the identity frame copies nothing, `frame_points`); a `PatternElement` with a `frame` is a pattern's shell in a frame, `size` world units
out at `r_max` — drawn with `BoxAxes(; equal_axes=true)`. `test/vehicle_pattern_demo.jl`.

An element can answer `plot3_geometry(element, state, style)` (and `has_plot3_geometry` → true): its
triangles and edges in **data** space, with no camera in it — built once per `plot3_geometry_key` and
cached. That key hashes content via `plot3_content_hash` (FNV over the arrays' bits), **not**
`Base.hash`, which for a struct holding arrays goes by identity — a UI rebuilding its elements every
frame would miss every frame. A new geometry element defines all three methods.

On GL the plot uploads geometry once per key and draws it with a depth buffer through `custom_draw`,
after the layers (a globe) and before what the rest project: an element without geometry (scatter,
line, arrows) still projects its `Plot3Primitive`s each frame, drawn in the same depth pass each flat
at its sort depth pulled toward the viewer by its own radius — a disc's, half a line's width — so a
marker sitting on a curved surface is not cut into by it (`plot3_screen_vertex_array`). For the geometry: the camera is uniforms, the vertex shader repeats
`surface_cube_point`/`surface_project_cube`/`surface_depth_cube`, the fragment shader repeats
`plot3_facet_shade` and the winding cull — change both sides together. Edges are screen-widened quads,
anti-aliased in the shader (widened by `anti_aliasing_width_points()` beyond their half-width and faded
across it), whose corners take their facet's plane depth (else they dash on slanted facets) and which test but do
not write depth (an edge two facets share is drawn twice, translucent). A vector export goes the CPU way, the geometry projected
by `project_plot3_geometry!` into the same stable sort. **Translucency** (alpha < 1, per triangle and
per screen primitive) is a second pass on the GPU: everything opaque first, writing depth, then — depth
written no more — the translucent triangles of *every* element together, in one indexed array per
combination of elements (`plot3_translucent_scene`), re-sorted far to near every draw
(`plot3_translucent_depths`, `GL.update_indices!`) and drawn in runs (`GL.draw(vao, range)`), tested
per pixel against the opaque depth. One sort, not one per element: sorted as wholes, two shells
that pass through each other showed one drawn over the other, the seam where they cross gone. An
element's edges and the translucent screen primitives are slotted into that run by depth
(`plot3_translucent_events`). Two triangles that themselves cross are still in one order or the other
(weighted blended OIT would be the fix if that shows up). The surface and pattern plots' cache framebuffers have a depth attachment for this. A vector export over
`PLOT3_VECTOR_TRIANGLE_BUDGET` caps each element's triangles (water-filling, so small ones stay whole)
and reduces the rest by vertex clustering (`plot3_decimate.jl`), with a warning; the screen never is.

### Batched meshes (`composite_components/plot/draw/mesh_draw.jl`)

`TriangleMesh` + `draw_triangle_mesh` is the one fill primitive that draws many shapes per call.
Rectangles and texture blits are one quad each, streamed through a buffer that lives as long as the
context (`components/common/quad_stream.jl`) rather than given buffers and a VAO per draw; that is
right for a rectangle and ruinous for the few thousand facets of a `Plot3`. It rests on submission order being
composition order: with the depth test off, one indexed `GL_TRIANGLES` draw composites its triangles
in index order, so a mesh appended far-to-near draws exactly as one call per facet would. Facets
share edge vertices exactly and are not anti-aliased, so they tile without a seam; the vector
backends stroke each triangle in its own fill colour, because an SVG/PDF reader anti-aliases every
polygon and would otherwise show a hairline along every shared edge.

**Buffers built for one draw come from a `ScratchPool`** (`components/common/ScratchPool.jl`): a
3D plot's primitive lists and screen mesh, a line plot's `LineBatch` and points. `take_scratch!`,
fill, draw, `give_back_scratch!` — a redrawn plot otherwise rebuilds them from empty each frame,
which was most of what a frame allocated while a plot moved. Only give back what nothing keeps
(uploads, the flat batch and the vector backends all copy before the draw returns); a new pool joins
`clear_scratch_pools!`. Sort with a pooled buffer as `sort_plot3_primitives!` does: `MergeSort`
ignores `scratch` and allocates half the list per sort, `DEFAULT_STABLE` takes it. A two-point line
is `add_line!(batch, a, b, …)`, not a vector of two. A rectangle's corners are a `RectangleCorners`, four named corners in a struct
(`generate_rectangle_vertices`), which is what every rectangle primitive takes. Layout containers allocate one vector of child rectangles per layout and none per measure
(`intrinsic_layout`, `weighted_share`). Text is laid out in the one glyph batch
(`get_global_text_batch`), a `TextView`'s lines are `SubString`s of its text (`wrap_text_lines!`), and
parsed Markdown is kept by text and style (`MARKDOWN_PARSE_CACHE`; never a text with an image line,
whose block changes as the file loads) — the blocks are shared, so nothing may change them. What a
block's layout needs that depends only on its text is worked out as it is parsed (a line's `words`).

### File access off the render thread (`src/gcsafe_io.jl`)

Moving a file read into a `Threads.@spawn` does not keep it from stopping the window. A thread
inside an ordinary `ccall` cannot be stopped for garbage collection, and Base's file calls (`open`,
`read`, `stat`, `readdir`) are plain `ccall`s — so a read waiting on a slow or vanished server
holds up the next collection, and the frame loop collects periodically. `gcsafe_stat`,
`gcsafe_read`, `gcsafe_readdir` and the `GcsafeFile` stream mark the thread GC-safe for exactly the
system call (`@gcsafe_syscall`, over `jl_gc_safe_enter`/`leave`); nothing inside may allocate.
Markdown images are read this way. POSIX only; elsewhere they fall back to Base.

### Coordinates and DPI

Layout happens in "effective points" (logical GLFW coordinates divided by an optional manual scale); rendering maps that space to the framebuffer via orthographic projection matrices. `src/dpi_scaling.jl` provides conversions (`fugl_to_pixels`, `pixels_to_fugl`, etc.) — overlays and pixel-perfect rendering use a separate pixel-based projection matrix.

### Rendering

**GL objects are Fugl's own, on ModernGL** (`src/gl/`, the `Fugl.GL` module — GLAbstraction was
removed): `Program` (every uniform's and attribute's location read once at link, so `gluniform` is a
dictionary lookup and a name the shader dropped is ignored), `generate_buffers`/`VertexArray`/`draw`,
`Texture` (pixel types by method — numbers, grays, RGB(A), BGR(A) — a matrix's first dimension across),
`texsubimage`, `update!`. Three rules: **a finalizer never calls GL** — it queues the id, and the frame
loop deletes the queue on the render thread (`GL.delete_released!`); **an object made for one draw is
freed after it** (`retire!`, `GL.free!`); **ids belong to a context** — whoever makes a context current
calls `GL.begin_context!()` first, and ids queued from an older one are dropped, not deleted. Uploads
root their arrays (`GC.@preserve`), and attribute vectors of unequal length are an error, not a
silently unbound attribute.

**Flat quads are recorded, not drawn** (`components/common/flat_batch.jl`). Rectangles, gradient and
rounded rectangles, glyphs, render-cache blits and line segments — UI lines (`draw_line`) and plot
lines with caps (`LineBatch`), one quad each with corners computed on the CPU — go into one
`FlatBatch` through the base program (kind per vertex; a rounded rectangle's border, shape and radii
and a line's width, pattern and cap in a buffer texture), and are drawn
together, in order, when something needs them drawn: `GL.flush_pending!`. The batch keys only on
projection and texture; the rest is GL state, so **whatever changes GL state a pending quad depends
on must flush first**. `GL.bind` of a program or texture, texture writes, `GL.free!` and every raw
draw call do already, as do the framebuffer, viewport, scissor, blend and clear functions in
`gl_context_state.jl`; a new state change or read-back (`glReadPixels`) outside them needs a
`flush_draws!()`. The frame loop flushes before the swap. The base program's two samplers (`image`,
`shape_data`) are put on units 0 and 1 as it links: on one unit, a `sampler2D` beside a `samplerBuffer`
makes every draw through it a `GL_INVALID_OPERATION` on macOS. ArrayApp draws through `Fugl.prog[]` with
its own buffers and the `mode` uniform, which a vertex without the `kind` attribute falls back to.
`GL.DRAW_STATS` counts draws, binds and flushes; `test/draw_call_benchmark.jl` prints them per frame.

**Drawing with a shader of your own goes through `custom_draw`** (`components/common/custom_draw.jl`;
the `CustomDraw` view wraps it). It flushes the batch, calls `draw(area::CustomDrawArea)` (the rectangle
in points, the projection, the same rectangle in framebuffer pixels for `glViewport`/`glScissor`),
then restores everything Fugl draws with (framebuffer, viewport and scissor from the tracker, blend
rule, depth test and depth writes, culling, colour mask, program, vertex array, texture unit 0). That is the place for
3D work with its own depth buffer and shaders. Fugl primitives called inside are recorded and land on
top afterwards; vector backends draw nothing for it.

Shaders live in `src/shaders.jl` with a registration mechanism (`register_shader_initializer!`) so subsystems (e.g. plots) can add their own; see `docs/src/adding_shaders.md`. Global GL state (viewport, framebuffer stack) is tracked in `src/gl_context_state.jl`. `screenshot(ui_function, file, w, h)` renders one frame to an offscreen framebuffer — this is how docs generate their images and how you can verify visual changes headlessly.

### Render backends (src/render_backend.jl)

Which drawing actually happens is selected by the backend in `CURRENT_BACKEND`: `GLBackend` (the default, installed by `run` and `screenshot`), `NullBackend` (runs the whole `interpret_view` pass and drops the draw calls), or the vector backends `SVGBackend` and `PDFBackend`. A backend is added by defining methods, not by re-plumbing components — and by joining `SupportedBackend` (`backends/current_backend.jl`), the closed `Union` `current_backend()` returns. Closed so that each `draw_x(current_backend(), …)` is split into four static calls, which `juliac --trim` needs; four is also Julia's union-splitting limit, so a fifth backend needs another way. A call is only split when its *other* arguments are concrete: a style field typed `Vec4{<:Float32}` (not concrete) left `Container`'s background a dynamic call — type such fields `Vec4{Float32}`.

Every drawing primitive is three definitions: an argument-less wrapper forwarding to `current_backend()`, a `::RenderBackend` fallback that does nothing, and a `::GLBackend` method holding the OpenGL code. **Components never mention a backend** — they keep calling the wrapper. When adding a draw primitive, follow that shape, and keep backend-independent CPU work (geometry generation, text batching) *above* the seam so it still runs under `NullBackend`; where that isn't possible, give `NullBackend` its own method that does the CPU work and discards it (see `draw_line`).

### Drawing SVG images (`src/components/image/svg_picture.jl`, the `SVG` module)

Raster images are PNG and JPEG only, read by `decode_image` (`components/image/decode_image.jl`)
into `Matrix{RGBA{N0f8}}`: PNG by `decode_png` (`decode_png.jl`, Julia on the zlib Julia ships —
every colour type, depth, `tRNS` and Adam7; `gAMA`/`iCCP` ignored, samples taken as sRGB), JPEG by
TurboJPEG. A damaged or hostile file must give `nothing`, never throw (`test/test_png_decode.jl`
fuzzes it). PNG is written by `encode_png` (`backends/png.jl`), which is what `screenshot`,
`render_png` and SVG's embedded images use. FileIO, ImageIO and libpng are gone (the first two do
not trim).

`Image("x.svg")` and a Markdown `![](x.svg)` draw an SVG document, the other direction from the
SVG backend. Reading and rasterizing it are the **`SVG` submodule** (`src/SVG/`, `Fugl.SVG`), which knows
nothing of views: `SVG.read_svg` turns a document into `SvgShape`s — outlines as cubics already
carried through every transform into the document's pixel space, with paint, stroke and clip resolved
(paths and the basic shapes, `use`, CSS with simple selectors, gradients, clip paths, dashes, text
outlined from FreeType in the font it is handed) — and `SVG.rasterize_svg` draws them on the CPU:
curves flattened, strokes turned into the polygons they cover (one winding, so a translucent stroke's
overlapping pieces cover a pixel once), coverage by a scanline fill sampled 16 times down a pixel and
exact across it. Fugl reads through `read_svg_drawing`, which hands it `DEFAULT_FONT_PATH` (no font
when FreeType is not active, so text is left out). An `SvgPicture` is measured at the document's
declared size and rasterized at the size it is drawn times `render_scale()`, a few sizes kept — so an
icon is sharp at any size and DPI. The rasterizing runs above the backend seam; only the
`RasterPicture` it makes touches GL. The package keeps FreeType faces of its own: the text views load
and read a face's glyph slot in two steps, and a background read loading a glyph between them would
hand them the wrong one; `clear_font_cache!` clears them too (`SVG.clear_text_fonts!`). Not read:
masks, filters, patterns, markers, embedded images, `textPath`; group opacity is applied per member.
The XML parser (`Fugl.XML`) trims the whitespace at the edges of a text node, so a space just before a
`<tspan>` is lost.

### Rasterizing a view (src/backends/raster_export.jl)

`render_png(ui_function; width, height)` renders one frame into an offscreen framebuffer on the
**caller's** OpenGL context and returns PNG bytes with an alpha channel. Unlike `screenshot` it
creates no window and drops no caches, so it is safe to call from inside a running frame — which is
the point: an application can put a raster copy on the clipboard beside a vector one as it copies.
It returns `nothing` without a context, since rasterizing is precisely what needs the GPU.

### The vector backends (src/backends/)

`render_svg` / `save_svg` and `render_pdf` / `save_pdf` run the same frame as `render_headless` and
return a document. Because it is the real render path, a component exports without knowing either
format exists.

**Everything geometric is shared, in `backends/vector_common.jl`** (plus `vector_text.jl` and
`vector_image.jl`): dash rhythm, marker corners, the inset a border needs, the rounded-rectangle
spec, plot transforms, glyph positions, colormapped images. SVG and PDF differ only in *spelling* —
`<polygon points=…>` against `m`/`l`/`h`/`f`. When adding to a vector backend, ask whether the new
code decides what a shape *is* (shared) or how it is written (per-format). A third format should
need only the second kind.

Both backends answer `vector_output(backend)` with true (below), share the affine helpers in
`render_backend.jl`, and expose the same emission helpers — `emit_polyline`, `emit_marker`,
`emit_filled_polygon` — so a *caller* with drawing primitives of its own can write one method for both.

Two things make that work beyond the primitive methods:

- **Coordinates pass through untouched.** The root projection is `ortho(0, w, h, 0)` — origin top
  left, y down — which is exactly SVG user space, so no projection matrix is applied on the way out.
  Keep that equivalence in mind before changing the root projection.
- **`vector_output(backend)`.** Components that rasterize into an offscreen framebuffer and blit the
  texture (`Plot`, `PolarPlot`, `SmithPlot`, `Plot3`, `TextBox`, `CodeEditor`) cannot do
  that here: there is no texture, and the content would be emitted at the framebuffer's origin
  instead of where the component sits. They all draw through **`cached_draw`**
  (`components/common/render_cache.jl`), which draws the content straight to its real position when
  `vector_output` is true, over its background as an explicit rectangle — a vector backend's
  `clear_color_buffer` means the whole page. **A new framebuffer-caching component calls
  `cached_draw`** with its cache id, a content hash and a `draw(x, y, width, height, projection)`;
  it does not handle the framebuffer, the hash comparison or this branch itself. The hash covers
  everything the picture depends on; where the view is drawn is not part of the key, so a view that
  only moves (a scrolling page) is blitted, not drawn again. A `draw` that needs
  a depth buffer asks for one (`with_depth=true`) and checks `drawing_into_depth_cache`, false where
  it is drawing straight to the page.

Clipping rides on the scissor stack: `push_scissor!`/`pop_scissor!` call `begin_clip`/`end_clip`,
which the SVG backend turns into nested `<g clip-path>` groups. The pairs are always balanced,
including `without_scissor_clip`'s suspension. `begin_group`/`end_group` is the same mechanism for a
transform, which is how `Rotate` expresses itself; on the GL backend the same affine goes into the
projection matrix (`projection_with_affine`), so a rotation is never an offscreen render.

**Text.** Both formats place text using Fugl's own metrics (`glyph_layout`) rather than the reader's,
so a label lands where the geometry drawn around it expects. PDF positions every glyph with its own
text matrix; SVG anchors the run and pins its width with `textLength`. SVG *cannot* use a
multi-value `x` even though it is valid SVG 1.1 — MuPDF ignores it and drops every label to x=0, so
an export that only survived in a browser was the result. PDF embeds the font as a Type0/Identity-H
CIDFontType2 with a ToUnicode CMap, which is what makes the app's Greek and arrows render and the
text searchable; SVG embeds it as a base64 WOFF `@font-face` when asked (`embed_fonts`).
With `text_as_outlines=true` SVG text is shapes instead, for renderers that take no embedded font: each
glyph is a path in `<defs>` once per face (`glyph_definition!`), in font units, and a run is a group scaled
to the text size holding a `<use>` per character at `glyph_layout`'s positions. A line with a glyph that has
no outline (the stub face, a bitmap font) falls back to `<text>`.

**Only the glyphs drawn are embedded** (`backends/vector_font.jl`). Each document records the
characters it drew per face — PDF its `glyph_ids`, SVG `record_characters!` — and `subset_truetype`
empties every other outline, so a sheet carries tens of kilobytes of a 3 MB font. Glyph numbers are
kept rather than renumbered: the PDF content stream addresses glyphs by their index in the original
face, and only `glyf`/`loca` have to be understood (a composite keeps what it is built from). The
`loca` and `hmtx` that leaves, long and mostly zeros, are what compression is for — Flate in the PDF,
WOFF's per-table zlib in the SVG. A PDF gets the tables a reader takes from an embedded TrueType font;
an SVG's also gets a character map of exactly the characters drawn, `name`, `OS/2` and a nameless
`post`, which browsers' font sanitizers want. A font that is not TrueType is embedded whole. The OFL
allows a subset embedded in a document (OFL-FAQ 1.12).

**PDF specifics.** PDF's origin is bottom-left with y up, and its unit is 1/72 inch — both handled
once by the matrix the content stream opens with (`page_transform`), so primitives emit Fugl
coordinates and ignore the question. Text and image placement matrices carry a compensating `-1` to
undo that flip. `pdf_number` must never emit exponent notation; PDF's parser rejects it.

**A trap worth knowing about.** Traces, stems and markers skip rebuilding their CPU points when the
GPU already holds the geometry, by passing an *empty* point vector and letting the draw call bind
the resident buffer. A vector backend has no such buffer and would draw nothing — and only for
plots that had already been on screen, so a fresh test process never reproduces it while the running
app exports blank plots. `polyline_buffer_resident` is false unless `gl_active()` for exactly this
reason; any new cache shortcut of that shape needs the same guard.

**Known gaps.** A textured quad that only has a texture needs a live GL context, so it is omitted.
An `Image` keeps its pixels (`RasterPicture`, `image_picture`; an SVG file is rasterized on the CPU) and
is embedded; colormapped plot data is the exception too, via a CPU-side `colormap_color` mirroring
the shader's stops (`COLORMAP_STOPS` — edit both together). Interpolated quads become a linear ramp
along their dominant axis. `test/test_svg_backend.jl` and `test/test_pdf_backend.jl` run the whole
component zoo through each backend.

**Every render entry point must restore `GL_STATE`.** `render_headless`, `render_svg` and
`render_pdf` all reseed the tracker for their own surface with `initialize_gl_state_headless!`,
which empties the framebuffer, viewport and scissor stacks. Called from *inside* a live frame —
which is the whole point of vector export — that hands the frame back a tracker describing the
export, and the next `pop_viewport!` restores the export's rectangle as a real `glViewport`, drawing
the rest of the frame into a corner of the screen. They bracket themselves with
`snapshot_gl_state`/`restore_gl_state!`; a new entry point that reseeds the tracker must too.

`render_headless(ui_function; freetype)` renders one frame with no GL context at all — used by the precompile workload (`src/precompile.jl`) and by `test/test_headless.jl`, which renders `component_zoo()` and will fail loudly if a new GL call escapes the seam.

Fonts come from the merged `FreeType` submodule (`src/FreeType/`, `Fugl.FreeType`; `FreeType` = raw bindings,
`FreeType.Abstraction` = `FTFont`/`renderface`/`findfont`), not from FreeTypeAbstraction.jl.

Windows and input come from the vendored `GLFW` submodule (`src/GLFW/`, `Fugl.GLFW`, GLFW.jl v4.0.1 on
`GLFW_jll`), not from the GLFW.jl package; tests write `using Fugl: GLFW`. Its callbacks are kept in
`CallbackSlot`s so a trimmed program can call them — `src/GLFW/README.md` says what changed and why.

XML is parsed by the vendored `XML` submodule (`src/XML/`, `Fugl.XML`, XML.jl 0.3.8), not the XML.jl
package: the SVG reader uses it, and so does Buer, through Fugl. The changes that make it trim are
marked "For `juliac --trim`"; its own tests are `test/xml/`.

Text has a second seam: `freetype_active()` is false when FreeType is unavailable (notably during JuliaC image generation, which does not run module `__init__`s), and font lookups then return `STUB_FONT` with synthesized metrics of the same types. Glyph packing writes into `atlas.atlas_data` unconditionally; the GPU upload is deferred to `ensure_atlas_texture!`, which is why `measure`/layout works with no context.
