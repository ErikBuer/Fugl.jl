# A program that `juliac --trim=safe` compiles with no verifier errors, and that runs: it lays out,
# clicks, sends a key to and draws (under `NullBackend`) the converted containers around a view of
# its own. What TODO.md's items are checked against; add to it as more of Fugl trims.
#
#   julia --project=<env with JuliaC and Fugl> -m JuliaC --output-exe layout_app --project <env> \
#       --trim=safe --experimental test/trim/layout_app.jl
#   ./layout_app    # clicks: 11, pressed: false, swatches drawn: 20  (as `julia test/trim/layout_app.jl`)
#
# Text is left out until fonts load in a trimmed program.
module App
using Fugl
using Fugl: measure, detect_click, interpret_view, InputState, InteractionState, LeftButton,
    with_backend, NullBackend
struct Swatch <: AbstractView
    width::Float32
    height::Float32
end
Fugl.measure(view::Swatch) = (view.width, view.height)
Fugl.measure_height(view::Swatch, ::Float32) = view.height
Fugl.preferred_height(::Swatch) = true
const drawn = Ref(0)
function Fugl.interpret_view(view::Swatch, x::Float32, y::Float32, width::Float32, height::Float32,
        projection::Fugl.Mat4{Float32}, cursor::Fugl.Point2f, window::Fugl.Size)
    drawn[] += 1
    Fugl.draw_rectangle(Fugl.current_backend(), Fugl.generate_rectangle_vertices(x, y, width, height),
        Fugl.Vec4f(1, 0, 0, 1), projection)
    return nothing
end

const clicks = Ref(0)
const button_state = Ref(InteractionState())

function ui()
    return Column(
        Container(Swatch(50, 20);
            interaction_state=button_state[],
            on_interaction_state_change=state -> button_state[] = state,
            on_click=() -> clicks[] += 1),
        Row(Swatch(1, 2), Swatch(3, 4)),
        Padding(AlignCenter(IntrinsicSize(Swatch(5, 5))), 2f0),
        FixedSize(FlexibleWidth(Swatch(1, 1)), 10, 10),
        Focus(KeyListener(Swatch(4, 4), Fugl.GLFW.KEY_A, () -> clicks[] += 10); is_focused=true),
        HorizontalSplitContainer(Swatch(1, 1), Rotate(Swatch(2, 2); rotation_degrees=90f0)),
        VerticalScrollArea(Column(Swatch(3, 3), Swatch(3, 3))),
    )
end

function frame(input::InputState)
    view = ui()
    click = detect_click(view, input, 0f0, 0f0, 100f0, 100f0, Int32(0))
    click === nothing || click.action()
    projection = Fugl.get_orthographic_matrix(0f0, 100f0, 100f0, 0f0, -1f0, 1f0)
    with_backend(NullBackend()) do
        interpret_view(view, 0f0, 0f0, 100f0, 100f0, projection, Fugl.Point2f(input.x, input.y), Fugl.Size(100f0, 100f0))
    end
    return nothing
end

function (@main)(args::Vector{String})::Cint
    Fugl.set_current_dpi_scaling!(Fugl.create_dpi_scaling_ref())
    input = InputState()
    input.x = 10f0
    input.y = 2f0
    push!(input.key_events, Fugl.KeyEvent(Int32(Fugl.GLFW.KEY_A), Int32(0), Int32(1), Int32(0)))
    input.mouse_down[LeftButton] = true
    frame(input)
    input.mouse_down[LeftButton] = false
    input.mouse_up[LeftButton] = true
    frame(input)
    println(Core.stdout, "clicks: ", clicks[], ", pressed: ", button_state[].is_pressed, ", swatches drawn: ", drawn[])
    return 0
end
end
using .App: main
