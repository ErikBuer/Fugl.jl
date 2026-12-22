# A small app written the way a trimmed program needs it.
#
#     julia --project test/channels_demo.jl
#
# Julia calls `main` when the file is run as a script, and JuliaC uses it as the entry point.
using Fugl

# The app's state. `const`, so its type is fixed: a plain global could hold anything at any time,
# and every use of it would be a call the compiler cannot resolve.
const channels = Ref(["Antenna A", "Antenna B"])
const gain = Ref(SliderState(0.5f0, 0.0f0, 1.0f0))
const muted = Ref(false)

# Changes replace the state rather than edit it, as the views do.
add_channel!() = channels[] = [channels[]; "Antenna $('A' + length(channels[]))"]
remove_channel!(index) = channels[] = deleteat!(copy(channels[]), index)

const heading = TextStyle(size_points=20)

function channel_row(index, name)
    return Row(
        TextLabel(name; horizontal_align=:left),
        TextButton("Remove"; on_click=() -> remove_channel!(index)),
    )
end

function ChannelsApp()
    # A list of one view type: the column wraps each row itself.
    rows = [channel_row(i, name) for (i, name) in enumerate(channels[])]

    return Container(
        IntrinsicColumn(
            TextLabel("Channels"; style=heading, horizontal_align=:left),
            CheckBox(muted[]; label="Muted", on_change=value -> muted[] = value),
            HorizontalSlider(gain[]; on_state_change=state -> gain[] = state),
            TextLabel("Gain $(round(gain[].value; digits=2))"; horizontal_align=:left),
            isempty(rows) ? TextLabel("No channels") : IntrinsicColumn(rows),
            TextButton("Add channel"; on_click=add_channel!),
        ),
    )
end

function (@main)(args::Vector{String})::Cint
    Fugl.run(ChannelsApp; title="Channels", window_width_points=420, window_height_points=360)
    return 0
end
