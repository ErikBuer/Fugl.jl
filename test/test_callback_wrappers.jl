"""
Guardrail for storing callbacks as `Callback`s, not `::Function`s.

Struct fields must not be typed `Function` (or contain `Function` in a Union /
type parameter): a type-erased callback field severs the static call graph, so the
callback is JIT-compiled on first interaction instead of at tree construction, and
full AOT compilation (JuliaC --trim) cannot see through it. Store callbacks as
`VoidCallback` / `StateCallback{S}` / `Callback{...}` and coerce user input
with `wrap_callback` in the constructor (see src/callbacks.jl).

Higher-order function *arguments* are fine — this test only checks struct fields.
"""

using Test
using Fugl

# Deliberate exceptions, as "TypeName.fieldname" strings, with the reason documented here.
const FUNCTION_FIELD_ALLOWLIST = Set{String}([])

function type_contains_function(T)
    T === Function && return true
    T isa Union && return type_contains_function(T.a) || type_contains_function(T.b)
    T isa UnionAll && return type_contains_function(Base.unwrap_unionall(T))
    if T isa DataType
        for p in T.parameters
            type_contains_function(p) && return true
        end
    end
    return false
end

@testset "No type-erased ::Function struct fields" begin
    offenders = String[]
    for name in names(Fugl, all=true)
        t = try
            getfield(Fugl, name)
        catch
            continue
        end
        (t isa DataType && t.name.module === Fugl) || continue
        isabstracttype(t) && continue
        for (fname, ftype) in zip(fieldnames(t), fieldtypes(t))
            if type_contains_function(ftype)
                key = "$(t.name.name).$(fname)"
                key in FUNCTION_FIELD_ALLOWLIST || push!(offenders, "$key::$ftype")
            end
        end
    end
    if !isempty(offenders)
        @error "Type-erased Function fields found — use Callback types from src/callbacks.jl instead:" *
               "\n" * join(["  - $o" for o in offenders], "\n")
    end
    @test isempty(offenders)
end

include("runtime_dispatches.jl")

mutable struct CallbackTestBox
    value::Int
end

@testset "Callback" begin
    count = Ref(0)
    increment = wrap_callback(VoidCallback, () -> count[] += 1)  # Returns an Int, which is dropped
    increment()
    increment()
    @test count[] == 2
    @test wrap_callback(VoidCallback, increment) === increment

    # A return type is converted to; arguments are converted to the signature's types.
    add = Fugl.Callback{Float32,Tuple{Int,Float64}}((a, b) -> a + b)
    @test add(2, 0.5) === 2.5f0
    @test add(Int32(2), 1) === 3.0f0

    # `Any` passes whatever comes, `nothing` included.
    seen = Any[]
    record = Fugl.Callback{Nothing,Tuple{Any}}(x -> push!(seen, x))
    record(nothing)
    record(3)
    @test seen == Any[nothing, 3]

    # A union argument (boxed across the pointer, `UnionArgument`) arrives as its member, and is
    # converted to the union first — what a plot's hover callback is handed. `Any` does not trim.
    hovered = Union{Int,Nothing}[]
    hover = Fugl.Callback{Nothing,Tuple{Union{Int,Nothing}}}(index -> push!(hovered, index))
    hover(nothing)
    hover(Int32(3))
    @test isequal(hovered, Union{Int,Nothing}[nothing, 3]) && hovered[2] isa Int
    named = Fugl.Callback{Int,Tuple{Union{String,Nothing},Int}}((s, n) -> s === nothing ? n : length(s) + n)
    @test named(nothing, 1) == 1 && named("abc", 1) == 4

    # A mutable argument arrives as the caller's object, not a copy.
    box = CallbackTestBox(0)
    Fugl.Callback{Nothing,Tuple{CallbackTestBox}}(b -> b.value = 42)(box)
    @test box.value == 42

    # A union return comes back as either member.
    card = Fugl.Callback{Union{Nothing,AbstractView},Tuple{String}}(t -> isempty(t) ? nothing : Fugl.TextLabel(t))
    @test card("") === nothing
    @test card("x") isa AbstractView

    # A callback built inside another, as a click handler does.
    outer = wrap_callback(VoidCallback, () -> wrap_callback(VoidCallback, () -> count[] += 100)())
    outer()
    @test count[] == 102

    # A field typed `Callback` takes a closure through the default constructor.
    @test Fugl.ClickResult(1, () -> nothing).action isa VoidCallback

    # Calling one is static, whatever closure it holds: what `juliac --trim` needs.
    @test runtime_dispatches(c -> c(), (VoidCallback,)) == String[]
    @test runtime_dispatches((c, s) -> c(s), (StateCallback{Fugl.EditorState}, Fugl.EditorState)) == String[]
    @test runtime_dispatches((c, t) -> c(t), (Fugl.Callback{Union{Nothing,AbstractView},Tuple{String}}, String)) == String[]
    @test runtime_dispatches((c, i) -> c(i), (Fugl.Callback{Nothing,Tuple{Union{Int,Nothing}}}, Union{Int,Nothing})) == String[]
    # And the pointer's target, called with a union argument, calls the closure statically.
    hover = (index::Union{Int,Nothing}) -> nothing
    @test runtime_dispatches((callable, argument) -> Fugl.CallAs{Nothing}()(callable, argument),
        (typeof(hover), Fugl.UnionArgument{Union{Int,Nothing}})) == String[]
end

"""
    widened_invokes!(found, types, depth, seen)

What, below a call of `types`, was compiled for `Function` instead of a closure's own type:
every invoke of a Fugl method (or a keyword sorter) with a `Function` in its signature, and every
`wrap_callback` left to run-time dispatch, followed through the invokes five deep. Julia compiles
an argument a method only passes on, never calls, for `Function`, unless it is typed with a
parameter (`on_change::F … where {F}`); building the `Callback` is then a dispatch at run time.
"""
function widened_invokes!(found, @nospecialize(types), depth, seen)
    (depth > 5 || types in seen) && return found
    push!(seen, types)
    for result in Base.code_typed_by_type(types)
        for statement in result.first.code
            statement isa Expr || continue
            statement.head === :(=) && (statement = statement.args[2])
            statement isa Expr || continue
            if statement.head === :invoke
                instance = statement.args[1]
                instance isa Core.CodeInstance && (instance = instance.def)
                method = instance.def
                method isa Method || continue
                parentmodule(method) === Fugl || method.name === :kwcall || continue
                parameters = Base.unwrap_unionall(instance.specTypes).parameters
                any(p -> p === Function, parameters) && push!(found, string(method.name))
                widened_invokes!(found, instance.specTypes, depth + 1, seen)
            elseif statement.head === :call
                callee = statement.args[1]
                callee isa GlobalRef && callee.name === :wrap_callback && push!(found, "dynamic wrap_callback")
            end
        end
    end
    return found
end

@testset "Constructors specialize on the callbacks they pass on" begin
    # One call of each constructor that takes callbacks, every callback a closure capturing a
    # local, as an application's would. A constructor that grows past the inlining threshold
    # without `F` parameters shows up here.
    E = Fugl.EmptyView()
    nop = nothing
    callers = Pair{String,Any}[
        "TextField" => (n::Int) -> TextField(EditorState("a"); invalid_style=TextBoxStyle(), is_valid=t -> (n; true),
            on_state_change=s -> (n; nop), on_change=t -> (n; nop), on_focus=() -> (n; nop), on_blur=() -> (n; nop)),
        "FormattedTextField" => (n::Int) -> FormattedTextField(EditorState("1"); parser=t -> (n; (t, t)), validator=t -> (n; t),
            invalid_style=TextBoxStyle(), is_valid=t -> (n; true),
            on_state_change=s -> (n; nop), on_change=t -> (n; nop), on_focus=() -> (n; nop), on_blur=() -> (n; nop)),
        "NumberField" => (n::Int) -> NumberField(EditorState("1");
            on_state_change=s -> (n; nop), on_change=t -> (n; nop), on_focus=() -> (n; nop), on_blur=() -> (n; nop)),
        "TextBox" => (n::Int) -> TextBox(EditorState("a");
            on_state_change=s -> (n; nop), on_change=t -> (n; nop), on_focus=() -> (n; nop), on_blur=() -> (n; nop)),
        "CodeEditor" => (n::Int) -> CodeEditor(EditorState("a");
            on_state_change=s -> (n; nop), on_change=t -> (n; nop), on_focus=() -> (n; nop), on_blur=() -> (n; nop)),
        "Container" => (n::Int) -> Container(E; on_click=() -> (n; nop), on_mouse_down=() -> (n; nop),
            on_mouse_up=() -> (n; nop), on_interaction_state_change=s -> (n; nop)),
        "TextButton" => (n::Int) -> TextButton("a"; on_click=() -> (n; nop), on_mouse_down=() -> (n; nop),
            on_mouse_up=() -> (n; nop), on_interaction_state_change=s -> (n; nop)),
        "IconButton" => (n::Int) -> IconButton("a.png"; on_click=() -> (n; nop), on_mouse_down=() -> (n; nop),
            on_mouse_up=() -> (n; nop), on_interaction_state_change=s -> (n; nop)),
        "CheckBox" => (n::Int) -> CheckBox(true; on_change=v -> (n; nop), on_click=() -> (n; nop),
            on_interaction_state_change=s -> (n; nop)),
        "HorizontalSlider" => (n::Int) -> HorizontalSlider(SliderState(0.5, 0.0, 1.0);
            on_state_change=s -> (n; nop), on_change=v -> (n; nop), on_interaction_state_change=s -> (n; nop)),
        "VerticalSlider" => (n::Int) -> VerticalSlider(SliderState(0.5, 0.0, 1.0);
            on_state_change=s -> (n; nop), on_change=v -> (n; nop), on_interaction_state_change=s -> (n; nop)),
        "RotarySlider" => (n::Int) -> RotarySlider(RotarySliderState(0.5, 0.0, 1.0);
            on_state_change=s -> (n; nop), on_change=v -> (n; nop)),
        "Dropdown" => (n::Int) -> Dropdown(DropdownState(["a"]); on_state_change=s -> (n; nop), on_select=(v, i) -> (n; nop)),
        "Tree" => (n::Int) -> Tree(TreeState(nothing); on_state_change=s -> (n; nop), on_select=(p, q) -> (n; nop),
            on_context_menu=(p, f, x, y) -> (n; nop)),
        "Modal" => (n::Int) -> Modal(E, E; on_state_change=s -> (n; nop), on_click_outside=() -> (n; nop)),
        "Dialog" => (n::Int) -> Dialog(E, E; on_state_change=s -> (n; nop), on_close=() -> (n; nop),
            on_click_outside=() -> (n; nop)),
        "FileExplorer" => (n::Int) -> FileExplorer(FileExplorerState("."); on_state_change=s -> (n; nop),
            on_select=(a, b, c) -> (n; nop), on_open=(a, b, c) -> (n; nop)),
        "ContextMenu" => (n::Int) -> ContextMenu(E, ["a"]; on_state_change=s -> (n; nop), on_select=i -> (n; nop)),
        "PopupMenu" => (n::Int) -> PopupMenu(E, ["a"]; on_state_change=s -> (n; nop), on_select=i -> (n; nop)),
        "Row" => (n::Int) -> Row([E]; on_click=() -> (n; nop)),
        "Row..." => (n::Int) -> Row(E, E; on_click=() -> (n; nop)),
        "Column" => (n::Int) -> Column([E]; on_click=() -> (n; nop)),
        "Column..." => (n::Int) -> Column(E, E; on_click=() -> (n; nop)),
        "IntrinsicRow" => (n::Int) -> IntrinsicRow([E]; on_click=() -> (n; nop)),
        "IntrinsicRow..." => (n::Int) -> IntrinsicRow(E, E; on_click=() -> (n; nop)),
        "IntrinsicColumn" => (n::Int) -> IntrinsicColumn([E]; on_click=() -> (n; nop)),
        "IntrinsicColumn..." => (n::Int) -> IntrinsicColumn(E, E; on_click=() -> (n; nop)),
        "DropArea" => (n::Int) -> DropArea(E; on_drop=p -> (n; nop)),
        "DropArea(on_drop, child)" => (n::Int) -> DropArea(p -> (n; nop), E),
        "CustomDraw" => (n::Int) -> CustomDraw(a -> (n; nop)),
        "KeyListener" => (n::Int) -> KeyListener(E, Fugl.GLFW.KEY_A, () -> (n; nop)),
        "KeyListener with modifiers" => (n::Int) -> KeyListener(E, Fugl.GLFW.KEY_A, Fugl.GLFW.MOD_CONTROL, () -> (n; nop)),
        "KeyListener with KeyBindings" => (n::Int) -> KeyListener(E, [KeyBinding(Fugl.GLFW.KEY_A, () -> (n; nop)),
            KeyBinding(Fugl.GLFW.KEY_S, Fugl.GLFW.MOD_CONTROL, () -> (n; 1))]),
        "KeyListener(KeyBinding...)" => (n::Int) -> KeyListener(E, KeyBinding(Fugl.GLFW.KEY_A, () -> (n; nop)),
            KeyBinding(Fugl.GLFW.KEY_S, Fugl.GLFW.MOD_CONTROL, () -> (n; 1))),
        "Focus" => (n::Int) -> Focus(E; on_focus_change=f -> (n; nop), on_focus=() -> (n; nop), on_blur=() -> (n; nop)),
        "HorizontalSplitContainer" => (n::Int) -> HorizontalSplitContainer(E, E; on_state_change=s -> (n; nop)),
        "VerticalSplitContainer" => (n::Int) -> VerticalSplitContainer(E, E; on_state_change=s -> (n; nop)),
        "Table" => (n::Int) -> Table(["a"], [["b"]]; on_cell_click=(r, c) -> (n; nop), on_state_change=s -> (n; nop)),
        "VerticalScrollArea" => (n::Int) -> VerticalScrollArea(E; on_scroll_change=s -> (n; nop), on_click=(x, y) -> (n; nop)),
        "HorizontalScrollArea" => (n::Int) -> HorizontalScrollArea(E; on_scroll_change=s -> (n; nop), on_click=(x, y) -> (n; nop)),
        "CompletionItem" => (n::Int) -> Fugl.CompletionItem("a", "b"; on_accept=() -> (n; nop)),
        "MultiSelectList" => (n::Int) -> MultiSelectList(["a"], MultiSelectState(1); on_state_change=s -> (n; nop),
            on_change=s -> (n; nop)),
        "ColorPicker" => (n::Int) -> ColorPicker(ColorPickerState(); on_state_change=s -> (n; nop), on_change=c -> (n; nop)),
        "ColorField" => (n::Int) -> ColorField(ColorFieldState(); on_state_change=s -> (n; nop), on_change=c -> (n; nop)),
        "Tooltip" => (n::Int) -> Tooltip("a", E; on_state_change=s -> (n; nop)),
        "Popover" => (n::Int) -> Popover(E, E; on_state_change=s -> (n; nop)),
        "SmithPlot" => (n::Int) -> SmithPlot(SmithTrace[], SmithStyle(), SmithState(), s -> (n; nop)),
        "Plot3" => (n::Int) -> Plot3(Fugl.AbstractPlotElement[], Plot3Style(), Plot3State(), s -> (n; nop)),
        "Legend" => (n::Int) -> Legend(Fugl.AbstractPlotElement[]; on_click=i -> (n; nop), on_element_hover=i -> (n; nop)),
        "Plot" => (n::Int) -> Plot(Fugl.AbstractPlotElement[], PlotStyle(), PlotState(), s -> (n; nop);
            on_element_hover=i -> (n; nop)),
        "PolarPlot" => (n::Int) -> PolarPlot(Fugl.AbstractPlotElement[], PolarStyle(), PolarState(), s -> (n; nop);
            on_element_hover=i -> (n; nop)),
        "Tabs" => (n::Int) -> Tabs([("a", E)]; on_tab_change=i -> (n; nop)),
        "Markdown" => (n::Int) -> Markdown("a"; on_selection_change=s -> (n; nop)),
        "PDFPage" => (n::Int) -> Fugl.PDFPage(() -> (n; E)),
    ]
    offenders = String[]
    for (name, caller) in callers
        found = unique(widened_invokes!(String[], Tuple{typeof(caller),Int}, 0, Set{Any}()))
        isempty(found) || push!(offenders, name * ": " * join(found, ", "))
    end
    if !isempty(offenders)
        @error "Constructors compiled for `Function` rather than the closure they were given — type each " *
               "callback argument they only pass on with a parameter (`on_change::F=… ) where {F}`):\n" *
               join(["  - $o" for o in offenders], "\n")
    end
    @test isempty(offenders)
end
