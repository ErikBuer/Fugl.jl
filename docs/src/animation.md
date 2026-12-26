# Animation

```julia
using Fugl

const BLUE = Vec4f(0.2, 0.4, 0.8, 1.0)
const ORANGE = Vec4f(0.9, 0.5, 0.1, 1.0)

color = Ref(Transition(BLUE))
interaction = Ref(InteractionState())

function MyApp()
    Container(
        TextLabel("Click to change color");
        style=ContainerStyle(background_color=animate!(color[])),
        on_click=() -> color[] = retarget(color[], color[].to == BLUE ? ORANGE : BLUE; duration=0.3),
        interaction_state=interaction[],
        on_interaction_state_change=(s) -> interaction[] = s,
    )
end

Fugl.run(MyApp, title="Animation")
```
