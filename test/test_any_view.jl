using Test
using Fugl
using Fugl: ColumnView, RowView, IntrinsicColumnView, IntrinsicRowView, AnyView, ClickResult, InputState,
    measure, measure_width, measure_height, preferred_height, layout_weight, detect_click, apply_layout

include("runtime_dispatches.jl")

# A view of the test's own: no table was told about it, so it shows that wrapping finds its
# methods by ordinary dispatch.
struct Swatch <: AbstractView
    width::Float32
    height::Float32
end

const SWATCHES_DRAWN = Ref(0)

Fugl.measure(view::Swatch) = (view.width, view.height)
Fugl.measure_width(view::Swatch, ::Float32) = view.width
Fugl.measure_height(view::Swatch, ::Float32) = view.height
Fugl.preferred_height(::Swatch) = true
Fugl.interpret_view(::Swatch, x::Float32, y::Float32, width::Float32, height::Float32,
    projection_matrix::Fugl.Mat4{Float32}, cursor_position::Fugl.Point2f, window_size::Fugl.Size) =
    (SWATCHES_DRAWN[] += 1; nothing)
Fugl.detect_click(::Swatch, input_state::InputState, x::Float32, y::Float32, width::Float32, height::Float32, parent_z::Int32) =
    ClickResult(parent_z + 1, () -> nothing)

# Stands in for a method edited while the program runs (Revise).
struct Retuned <: AbstractView end
Fugl.layout_weight(::Retuned) = 1.0f0

@testset "AnyView" begin
    @testset "containers wrap their children" begin
        column = Column(TextLabel("label"), Swatch(10, 20))
        @test column.children isa Vector{AnyView}
        @test column.children[2].view isa Swatch

        # A vector of one type, one of mixed types, and `AnyView[...]` all give the same children.
        @test Row([Swatch(1, 1), Swatch(2, 2)]).children isa Vector{AnyView}
        @test Row(AbstractView[TextLabel("a"), Swatch(2, 2)]).children[2].view isa Swatch
        @test Row(AnyView[TextLabel("a"), Swatch(2, 2)]).children[2].view isa Swatch

        # Wrapping twice keeps one layer.
        wrapped = AnyView(Swatch(1, 2))
        @test AnyView(wrapped) === wrapped
        @test Column(wrapped).children[1] === wrapped

        @test Container(Swatch(1, 1)).child isa AnyView
        @test BaseContainer(Swatch(1, 1)).child isa AnyView
    end

    @testset "the table calls the view's own methods" begin
        @test measure(Column(Swatch(10, 20), Swatch(30, 5); spacing=0)) == (30.0f0, 25.0f0)
        @test measure(Row(Swatch(10, 20), Swatch(30, 5); spacing=4)) == (44.0f0, 20.0f0)
        @test measure_height(Column(Swatch(10, 20), Swatch(30, 5); spacing=0), 100.0f0) == 25.0f0
        @test measure_width(Row(Swatch(10, 20), Swatch(30, 5); spacing=0), 100.0f0) == 40.0f0

        # `IntrinsicColumn` asks each child whether it has a preferred height, then for it.
        layouts = apply_layout(IntrinsicColumn(Swatch(10, 20), Swatch(10, 5); spacing=0), 0.0f0, 0.0f0, 100.0f0, 100.0f0)
        @test [layout[4] for layout in layouts] == [20.0f0, 5.0f0]

        # A container adds its padding around what the table measured.
        padding = ContainerStyle().padding
        @test measure(Container(Swatch(10, 20))) == (10 + 2padding, 20 + 2padding)

        # Clicks come back through the table, with the z the view gave them.
        click = detect_click(Column(Swatch(100, 100)), InputState(), 0.0f0, 0.0f0, 100.0f0, 100.0f0, Int32(0))
        @test click isa ClickResult
        @test click.z_height == 2

        SWATCHES_DRAWN[] = 0
        render_headless(() -> Column(Swatch(10, 10), Row(Swatch(5, 5), Container(Swatch(1, 1)))); freetype=false)
        @test SWATCHES_DRAWN[] == 3
    end

    @testset "a method redefined after wrapping is the one called" begin
        view = AnyView(Retuned())
        @test layout_weight(view) == 1.0f0
        @eval Fugl.layout_weight(::Retuned) = 3.0f0
        @test Base.invokelatest(layout_weight, view) == 3.0f0
    end

    @testset "wrappers keep their child as an AnyView" begin
        sized = FixedSize(Swatch(10, 20), 30, 40)
        @test sized.child isa AnyView
        for view in (Padding(Swatch(1, 1)), Outset(Swatch(1, 1)), IntrinsicSize(Swatch(1, 1)),
            IntrinsicWidth(Swatch(1, 1)), IntrinsicHeight(Swatch(1, 1)), FlexibleSize(Swatch(1, 1)),
            FlexibleWidth(Swatch(1, 1)), FlexibleHeight(Swatch(1, 1)), FixedWidth(Swatch(1, 1), 5),
            FixedHeight(Swatch(1, 1), 5), AlignCenter(sized), AlignMiddle(sized), Rotate(Swatch(1, 1)),
            KeyListener(Swatch(1, 1), Fugl.GLFW.KEY_A, () -> nothing), DropArea(Swatch(1, 1)),
            ContextMenu(Swatch(1, 1), ["a"]), PopupMenu(Swatch(1, 1), ["a"]),
            Tooltip("tip", Swatch(1, 1)))
            child = hasfield(typeof(view), :child) ? view.child : view.wrapped_component
            @test child isa AnyView
            @test child.view isa Union{Swatch,Fugl.FixedSizeView}  # one layer, not an AnyView in an AnyView
        end
        @test VerticalScrollArea(Swatch(1, 1)).content isa AnyView
        @test HorizontalSplitContainer(Swatch(1, 1), TextLabel("b")).right isa AnyView
        @test Modal(Swatch(1, 1), TextLabel("b")).child isa AnyView
        @test Tabs([("a", Swatch(1, 1)), ("b", TextLabel("b"))]).tabs[2][2] isa AnyView
        @test Fugl.Pills([Swatch(1, 1), TextLabel("b")]).pills isa Vector{AnyView}

        # Measured and laid out through the table, as before.
        @test measure(Padding(Swatch(10, 20), 5.0f0)) == (20.0f0, 30.0f0)
        @test measure(AlignCenter(IntrinsicSize(Swatch(10, 20)))) == (10.0f0, 20.0f0)
        @test apply_layout(AlignCenter(IntrinsicSize(Swatch(10, 20))), 0.0f0, 0.0f0, 100.0f0, 100.0f0) ==
              (45.0f0, 40.0f0, 10.0f0, 20.0f0)
        # `IntrinsicSize` lays out the rectangle it draws its child in, whatever the child is.
        @test apply_layout(IntrinsicSize(Column(Swatch(10, 20); spacing=0)), 5.0f0, 6.0f0, 100.0f0, 8.0f0) ==
              (5.0f0, 6.0f0, 10.0f0, 8.0f0)
    end

    @testset "aligners still want a sized child" begin
        @test_throws ArgumentError AlignCenter(Swatch(1, 1))
        @test_throws ArgumentError AlignTop(TextLabel("a"))
        @test AlignCenter(AnyView(IntrinsicSize(Swatch(1, 1)))).child.view isa Fugl.IntrinsicSizeView
    end

    @testset "Focus keeps its child's type" begin
        # It hands its child `is_focused`, which is not in the table, so the call has to stay static.
        listened = Ref(0)
        focus = Focus(KeyListener(Swatch(10, 10), Fugl.GLFW.KEY_A, () -> listened[] += 1); is_focused=true)
        @test focus.child isa Fugl.KeyListenerView
        input = InputState()
        push!(input.key_events, Fugl.KeyEvent(Int32(Fugl.GLFW.KEY_A), Int32(0), Int32(1), Int32(0)))
        detect_click(focus, input, 0.0f0, 0.0f0, 10.0f0, 10.0f0, Int32(0))
        @test listened[] == 1
        unfocused = Focus(KeyListener(Swatch(10, 10), Fugl.GLFW.KEY_A, () -> listened[] += 1); is_focused=false)
        detect_click(unfocused, input, 0.0f0, 0.0f0, 10.0f0, 10.0f0, Int32(0))
        @test listened[] == 1
    end

    @testset "KeyListener matches the modifiers exactly" begin
        fired = String[]
        press(key, mods) = (input = InputState();
            push!(input.key_events, Fugl.KeyEvent(Int32(key), Int32(0), Int32(1), Int32(mods))); input)
        G = Fugl.GLFW
        listener = KeyListener(Swatch(10, 10), [KeyBinding(G.KEY_S, () -> push!(fired, "s")),
            KeyBinding(G.KEY_S, G.MOD_CONTROL, () -> push!(fired, "ctrl-s")),
            KeyBinding(G.KEY_S, G.MOD_CONTROL | G.MOD_SHIFT, () -> push!(fired, "ctrl-shift-s"))])
        for mods in (0, G.MOD_CONTROL, G.MOD_CONTROL | G.MOD_SHIFT, G.MOD_SHIFT)
            detect_click(listener, press(G.KEY_S, mods), 0.0f0, 0.0f0, 10.0f0, 10.0f0, Int32(0))
        end
        @test fired == ["s", "ctrl-s", "ctrl-shift-s"]  # Shift alone is bound to nothing
        # The same through the argument form and the tuple vectors it replaces.
        @test KeyListener(Swatch(1, 1), KeyBinding(G.KEY_A, () -> nothing), KeyBinding(G.KEY_B, () -> nothing)).key_map |>
              keys |> Set == Set([(Int32(G.KEY_A), Int32(0)), (Int32(G.KEY_B), Int32(0))])
        @test KeyListener(Swatch(1, 1), Tuple{G.Key,Union{Nothing,Int32},Function}[(G.KEY_A, nothing, () -> 1),
            (G.KEY_A, G.MOD_CONTROL, () -> 2)]).key_map |> keys |> Set ==
              Set([(Int32(G.KEY_A), Int32(0)), (Int32(G.KEY_A), Int32(G.MOD_CONTROL))])
        @test only(keys(KeyListener(Swatch(1, 1), Tuple{G.Key,Function}[(G.KEY_A, () -> 1)]).key_map)) == (Int32(G.KEY_A), Int32(0))
        @test runtime_dispatches(detect_click, (Fugl.KeyListenerView, InputState, Float32, Float32, Float32, Float32, Int32)) == String[]
    end

    # What trimming needs: no call in a container's layout or drawing whose target is only known at
    # run time. Drawing reaches the render backend, a closed `Union` (`SupportedBackend`), so the
    # call on it is split into one static call per backend.
    @testset "containers dispatch nothing at run time" begin
        interpret_types(V) = (V, Float32, Float32, Float32, Float32, Fugl.Mat4{Float32}, Fugl.Point2f, Fugl.Size)
        for V in (ColumnView, RowView, IntrinsicColumnView, IntrinsicRowView)
            @test runtime_dispatches(measure, (V,)) == String[]
            @test runtime_dispatches(measure_width, (V, Float32)) == String[]
            @test runtime_dispatches(measure_height, (V, Float32)) == String[]
            @test runtime_dispatches(apply_layout, (V, Float32, Float32, Float32, Float32)) == String[]
            @test runtime_dispatches(interpret_view, interpret_types(V)) == String[]
        end
        for V in (Fugl.PaddingView, Fugl.IntrinsicSizeView, Fugl.FixedSizeView, Fugl.AlignHorizontalView,
            Fugl.FlexibleWidthView, Fugl.KeyListenerView)
            @test runtime_dispatches(measure, (V,)) == String[]
            @test runtime_dispatches(interpret_view, interpret_types(V)) == String[]
        end
        @test runtime_dispatches(interpret_view, interpret_types(Fugl.BaseContainerView)) == String[]
        @test runtime_dispatches(interpret_view, interpret_types(Fugl.ContainerView)) == String[]
        for f in (measure, preferred_height, layout_weight)
            @test runtime_dispatches(f, (AnyView,)) == String[]
        end
    end
end
