using Test
using Fugl
using Fugl: InputState, detect_click, reset_input_clip!, begin_pointer_frame!, dialog_rect,
    dialog_close_button_rect, dialog_separator_y, NoDialogGesture, MoveDialog, PressCloseButton,
    ResizeTopLeft, ResizeBottomRight, ResizeLeft, ResizeRight, ResizeTop, ResizeBottom

const PARENT_W = 800.0f0
const PARENT_H = 600.0f0

"""A dialog 200×100 in an 800×600 parent, reporting its state and whether it was closed."""
function test_dialog(state::DialogState, latest::Ref{DialogState}, closed::Ref{Bool}; resizable=true)
    return Dialog(Fugl.EmptyView(), Fugl.EmptyView();
        title="Test", child_width=200.0f0, child_height=100.0f0, state=state, resizable=resizable,
        on_state_change=(new_state) -> latest[] = new_state,
        on_close=() -> closed[] = true)
end

"""
One frame of input: the pointer at `(px, py)`, the left button `pressed`, with `down`/`up` for the
frame it went down or came up. Returns the state after the frame and the cursor it asked for.
"""
function dialog_frame(state::DialogState, closed::Ref{Bool}, px, py; pressed=false, down=false, up=false, double=false)
    latest = Ref(state)
    input = InputState()
    input.x = Float32(px)
    input.y = Float32(py)
    input.button_state[LeftButton] = pressed ? IsPressed : IsReleased
    input.mouse_down[LeftButton] = down
    input.mouse_up[LeftButton] = up
    input.was_double_clicked[LeftButton] = double
    reset_input_clip!()
    begin_pointer_frame!()
    result = detect_click(test_dialog(state, latest, closed), input, 0.0f0, 0.0f0, PARENT_W, PARENT_H, Int32(0))
    result === nothing || result.action()
    return latest[], requested_pointer()
end

@testset "Dialog" begin
    closed = Ref(false)
    probe = test_dialog(DialogState(), Ref(DialogState()), closed)
    (fx, fy, fw, fh) = dialog_rect(probe, 0.0f0, 0.0f0, PARENT_W, PARENT_H)
    @test (fx, fy, fw, fh) == (300.0f0, 250.0f0, 200.0f0, 100.0f0)  # Centred at its given size
    title_y = (fy + dialog_separator_y(probe.style, fy)) / 2

    @testset "pointer shapes" begin
        @test dialog_frame(DialogState(), closed, fx + 50, title_y)[2] == MovePointer
        @test dialog_frame(DialogState(), closed, fx + fw - 2, fy + fh - 2)[2] == ResizeNWSEPointer
        @test dialog_frame(DialogState(), closed, fx + 2, fy + fh - 2)[2] == ResizeNESWPointer
        @test dialog_frame(DialogState(), closed, fx + 2, fy + 60)[2] == ResizeEWPointer
        @test dialog_frame(DialogState(), closed, fx + fw + 2, fy + 60)[2] == ResizeEWPointer
        @test dialog_frame(DialogState(), closed, fx + 100, fy + fh - 2)[2] == ResizeNSPointer
        @test dialog_frame(DialogState(), closed, fx + 100, fy + 2)[2] == ResizeNSPointer
        @test dialog_frame(DialogState(), closed, fx + 100, fy + 80)[2] == ArrowPointer  # Content
        (bx, by, bs, _) = dialog_close_button_rect(probe.style, fx, fy, fw)
        @test dialog_frame(DialogState(), closed, bx + bs / 2, by + bs / 2)[2] == PointingHandPointer
    end

    @testset "moving by the title bar only" begin
        pressed, _ = dialog_frame(DialogState(), closed, fx + 50, title_y; pressed=true, down=true)
        @test pressed.gesture == MoveDialog
        moved, cursor = dialog_frame(pressed, closed, fx + 80, title_y + 20; pressed=true)
        @test (moved.offset_x, moved.offset_y) == (fx + 30, fy + 20)
        @test cursor == MovePointer
        # Anchored: the same pointer gives the same place, however many frames it took to get there.
        again, _ = dialog_frame(moved, closed, fx + 80, title_y + 20; pressed=true)
        @test (again.offset_x, again.offset_y) == (moved.offset_x, moved.offset_y)
        # Held against the parent's edge rather than off it.
        far, _ = dialog_frame(moved, closed, -500, -500; pressed=true)
        @test (far.offset_x, far.offset_y) == (0.0f0, 0.0f0)
        released, _ = dialog_frame(far, closed, -500, -500; up=true)
        @test released.gesture == NoDialogGesture

        # A press on the content starts nothing.
        content, _ = dialog_frame(DialogState(), closed, fx + 100, fy + 80; pressed=true, down=true)
        @test content.gesture == NoDialogGesture
    end

    @testset "resizing by a corner" begin
        pressed, _ = dialog_frame(DialogState(), closed, fx + fw - 2, fy + fh - 2; pressed=true, down=true)
        @test pressed.gesture == ResizeBottomRight
        grown, _ = dialog_frame(pressed, closed, fx + fw + 98, fy + fh + 48; pressed=true)
        @test (grown.offset_x, grown.offset_y, grown.width, grown.height) == (fx, fy, fw + 100, fh + 50)
        # Never below the size it was given.
        shrunk, _ = dialog_frame(pressed, closed, fx, fy; pressed=true)
        @test (shrunk.width, shrunk.height) == (fw, fh)

        # The top-left corner moves; the bottom-right one stays where it was.
        pressed, _ = dialog_frame(DialogState(), closed, fx + 2, fy + 2; pressed=true, down=true)
        @test pressed.gesture == ResizeTopLeft
        grown, _ = dialog_frame(pressed, closed, fx - 58, fy - 38; pressed=true)
        @test (grown.offset_x, grown.offset_y) == (fx - 60, fy - 40)
        @test (grown.offset_x + grown.width, grown.offset_y + grown.height) == (fx + fw, fy + fh)

        @test dialog_at_default_size(grown).width === nothing
    end

    @testset "resizing by a side" begin
        # The right side: wider, nothing else changes.
        pressed, _ = dialog_frame(DialogState(), closed, fx + fw - 2, fy + 60; pressed=true, down=true)
        @test pressed.gesture == ResizeRight
        grown, _ = dialog_frame(pressed, closed, fx + fw + 78, fy + 200; pressed=true)
        @test (grown.offset_x, grown.offset_y, grown.width, grown.height) == (fx, fy, fw + 80, fh)

        # The left side moves; the right one stays.
        pressed, _ = dialog_frame(DialogState(), closed, fx + 2, fy + 60; pressed=true, down=true)
        @test pressed.gesture == ResizeLeft
        grown, _ = dialog_frame(pressed, closed, fx - 48, fy; pressed=true)
        @test (grown.offset_x, grown.width, grown.height) == (fx - 50, fw + 50, fh)

        # The top side moves; the bottom stays. Below its thin band the title bar still moves it.
        pressed, _ = dialog_frame(DialogState(), closed, fx + 100, fy + 2; pressed=true, down=true)
        @test pressed.gesture == ResizeTop
        grown, _ = dialog_frame(pressed, closed, fx, fy - 28; pressed=true)
        @test (grown.offset_y, grown.width, grown.offset_y + grown.height) == (fy - 30, fw, fy + fh)
        @test dialog_frame(DialogState(), closed, fx + 100, title_y; pressed=true, down=true)[1].gesture == MoveDialog

        # The bottom side: taller, but never shorter than it was given.
        pressed, _ = dialog_frame(DialogState(), closed, fx + 100, fy + fh - 2; pressed=true, down=true)
        @test pressed.gesture == ResizeBottom
        @test dialog_frame(pressed, closed, fx, fy + fh + 38; pressed=true)[1].height == fh + 40
        @test dialog_frame(pressed, closed, fx, fy; pressed=true)[1].height == fh
    end

    @testset "maximizing by a double-click on the title bar" begin
        rect_of(state) = dialog_rect(test_dialog(state, Ref(state), closed), 0.0f0, 0.0f0, PARENT_W, PARENT_H)
        full = (0.0f0, 0.0f0, PARENT_W, PARENT_H)
        start = DialogState(offset_x=40, offset_y=30, width=320, height=200)
        # The clock is the test's: `settle` gives a state's animation the time to finish.
        clock = 100.0
        Fugl.begin_frame_time!(clock)
        settle(state) = (clock += 1.0; Fugl.begin_frame_time!(clock); state)

        double_click(state, px, py) = begin
            pressed, _ = dialog_frame(state, closed, px, py; pressed=true, down=true)
            dialog_frame(pressed, closed, px, py; up=true, double=true)[1]
        end
        maximized = double_click(start, 140, 30 + title_y - fy)

        # On its way: at its own place first, then growing, and turned around without a jump.
        @test rect_of(maximized) == (40.0f0, 30.0f0, 320.0f0, 200.0f0)
        Fugl.begin_frame_time!(clock + 0.05)
        halfway = rect_of(maximized)
        @test 0 < halfway[1] < 40 && 320 < halfway[3] < PARENT_W
        turned = Fugl.toggle_dialog_maximized(maximized; duration=0.2)
        @test !turned.maximized && all(isapprox.(rect_of(turned), halfway; atol=0.01))
        # Drawing it asks for the next frame while it moves, and for none once it is there.
        draw(state) = (Fugl.begin_redraw_requests!();
            render_headless(() -> test_dialog(state, Ref(state), closed); width=PARENT_W, height=PARENT_H);
            Fugl.NEXT_REDRAW_DEADLINE[] < Inf)
        @test draw(maximized)
        settle(maximized)
        @test !draw(maximized)

        # Grabbed on its way back, it is dragged from its own place, without a jump.
        returning = Fugl.toggle_dialog_maximized(maximized; duration=0.2)
        Fugl.begin_frame_time!(clock + 0.1)
        grabbed, _ = dialog_frame(returning, closed, 200, rect_of(returning)[2] + title_y - fy; pressed=true, down=true)
        @test grabbed.gesture == MoveDialog && rect_of(grabbed) == rect_of(returning)
        dragged, _ = dialog_frame(grabbed, closed, 210, rect_of(returning)[2] + title_y - fy; pressed=true)
        @test rect_of(settle(dragged)) == (50.0f0, 30.0f0, 320.0f0, 200.0f0)

        @test maximized.gesture == NoDialogGesture
        @test rect_of(maximized) == full
        # The size and place it had are kept, and a second double-click gives them back.
        @test rect_of(settle(double_click(maximized, 400, title_y - fy))) == (40.0f0, 30.0f0, 320.0f0, 200.0f0)

        # The top's resize band counts; a single click, a side and the content do not.
        @test double_click(start, 140, 32).maximized
        single, _ = dialog_frame(start, closed, 140, 30 + title_y - fy; pressed=true, down=true)
        @test !dialog_frame(single, closed, 140, 30 + title_y - fy; up=true)[1].maximized
        @test !double_click(start, 42, 130).maximized
        @test !double_click(start, 140, 130).maximized

        # Pressed and released within one frame, as a trackpad tap can be.
        tapped, _ = dialog_frame(start, closed, 140, 30 + title_y - fy; down=true, up=true, double=true)
        @test tapped.maximized && tapped.gesture == NoDialogGesture

        # Maximized, it has no resize grips: its very edge is title bar.
        @test dialog_frame(maximized, closed, 1, 1)[2] == MovePointer
        @test dialog_frame(maximized, closed, PARENT_W - 1, PARENT_H - 1)[2] == ArrowPointer

        # Dragged, it comes off at its old size under the pointer; a slip of the hand does not do it.
        pressed, _ = dialog_frame(maximized, closed, 400, 10; pressed=true, down=true)
        @test dialog_frame(pressed, closed, 402, 12; pressed=true)[1].maximized
        torn, _ = dialog_frame(pressed, closed, 400, 60; pressed=true)
        settle(torn)
        @test !torn.maximized && rect_of(torn) == (240.0f0, 50.0f0, 320.0f0, 200.0f0)
        moved, _ = dialog_frame(torn, closed, 420, 70; pressed=true)
        @test rect_of(moved) == (260.0f0, 60.0f0, 320.0f0, 200.0f0)

        # A dialog that cannot be resized cannot be maximized either.
        latest = Ref(DialogState(gesture=MoveDialog))
        input = InputState()
        input.mouse_up[LeftButton] = true
        input.was_double_clicked[LeftButton] = true
        detect_click(test_dialog(latest[], latest, closed; resizable=false), input,
            0.0f0, 0.0f0, PARENT_W, PARENT_H, Int32(0)).action()
        @test latest[].gesture == NoDialogGesture && !latest[].maximized

        @test rect_of(dialog_at_default_size(maximized))[3:4] == (200.0f0, 100.0f0)
        @test rect_of(DialogState(maximized=true)) == full  # Set from code: there at once
        Fugl.end_frame_time!()
    end

    @testset "closing on release over the close button" begin
        (bx, by, bs, _) = dialog_close_button_rect(probe.style, fx, fy, fw)
        cx, cy = bx + bs / 2, by + bs / 2
        closed[] = false
        pressed, _ = dialog_frame(DialogState(), closed, cx, cy; pressed=true, down=true)
        @test pressed.gesture == PressCloseButton && !closed[]
        dialog_frame(pressed, closed, cx, cy; up=true)
        @test closed[]

        # Pressed, then let go elsewhere: not closed.
        closed[] = false
        dialog_frame(pressed, closed, cx - 100, cy + 50; up=true)
        @test !closed[]
    end

    @testset "renders headless" begin
        state = DialogState(width=320.0f0, height=200.0f0)
        render_headless(() -> Dialog(Fugl.EmptyView(), TextLabel("body"); title="A dialog", state=state);
            width=800.0f0, height=600.0f0)
        @test true  # Laid out and drawn without error
    end
end
