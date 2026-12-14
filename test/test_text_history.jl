using Test
using Fugl
using Fugl: apply_editor_action, InsertText, DeleteText, MoveCursor, ClipboardAction, Undo, Redo,
    key_event_to_action, KeyEvent, GLFW

"""Type `text` a character at a time, as the keyboard does."""
type_text(state, text) = foldl((s, c) -> apply_editor_action(s, InsertText(string(c))), collect(text); init=state)

undo(state) = apply_editor_action(state, Undo())
redo(state) = apply_editor_action(state, Redo())

@testset "text history" begin
    @testset "a word typed is one step, its space included" begin
        state = type_text(EditorState(""), "hello world")
        @test state.text == "hello world"
        state = undo(state)
        @test state.text == "hello "
        state = undo(state)
        @test state.text == ""
        @test undo(state).text == ""   # nothing further back
        state = redo(redo(state))
        @test state.text == "hello world"
        @test state.cursor == Fugl.CursorPosition(1, 12)
    end

    @testset "a newline is a step of its own" begin
        state = type_text(EditorState(""), "a\nb")
        @test [undo(state).text, undo(undo(state)).text, undo(undo(undo(state))).text] == ["a\n", "a", ""]
    end

    @testset "backspaces gather into one step, and moving the cursor ends a step" begin
        state = type_text(EditorState(""), "abcdef")
        state = apply_editor_action(state, DeleteText(:backspace))
        state = apply_editor_action(state, DeleteText(:backspace))
        @test state.text == "abcd"
        state = apply_editor_action(state, MoveCursor(:home, false))
        state = type_text(state, "x")
        @test state.text == "xabcd"
        state = undo(state)
        @test state.text == "abcd"
        state = undo(state)
        @test state.text == "abcdef"
    end

    @testset "an edit after an undo throws the redo away" begin
        state = undo(type_text(EditorState(""), "one two"))
        @test state.text == "one "
        state = type_text(state, "three")
        @test redo(state).text == "one three"
        @test undo(state).text == "one "
    end

    @testset "a state held on to keeps its own history" begin
        before = type_text(EditorState(""), "keep")
        after = type_text(before, " more")
        @test undo(before).text == ""
        @test undo(after).text == "keep "
        @test undo(before).text == ""
    end

    @testset "the keyword constructor carries the history; a fresh state has none" begin
        state = type_text(EditorState(""), "abc")
        @test undo(EditorState(state; is_focused=true)).text == ""
        @test undo(EditorState("abc")).text == "abc"
    end

    @testset "Ctrl/Cmd+Z undoes, with Shift or Y it redoes" begin
        for mod in (GLFW.MOD_CONTROL, GLFW.MOD_SUPER)
            @test key_event_to_action(KeyEvent(Int32(GLFW.KEY_Z), Int32(0), Int32(GLFW.PRESS), Int32(mod))) isa Undo
            @test key_event_to_action(KeyEvent(Int32(GLFW.KEY_Z), Int32(0), Int32(GLFW.PRESS), Int32(mod | GLFW.MOD_SHIFT))) isa Redo
            @test key_event_to_action(KeyEvent(Int32(GLFW.KEY_Y), Int32(0), Int32(GLFW.PRESS), Int32(mod))) isa Redo
        end
    end
end
