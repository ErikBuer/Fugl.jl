using Test
using Fugl
using GeometryBasics: Point2f
using Fugl: EditorState, CursorPosition, spelling_words, misspelled_words, completion_menu, completion_source,
    accept_completion, misspelled

@testset "Spelling" begin
    words(line) = [String(collect(line)[word]) for word in spelling_words(line)]

    @testset "only prose is checked" begin
        @test words("The SDR recieves `codez` at https://x.io, \\gammma x1 max_len don’t JuliaC a teh.") ==
              ["The", "recieves", "at", "don’t", "teh"]
    end

    checker = WordListSpellChecker(Set(["a", "cat", "the", "tea"]))

    @testset "the word being typed is left alone" begin
        @test misspelled_words(checker, "a teh") == [3:5]
        @test misspelled_words(checker, "a teh"; caret_column=6) == UnitRange{Int}[]
    end

    @testset "a correction replaces the whole word the caret is in; learning it ends the corrections" begin
        source = completion_source(LatexCompletion(), checker)
        inside = EditorState(EditorState("a teh cat"); cursor=CursorPosition(1, 4), is_focused=true)
        menu = completion_menu(inside, source)
        @test [item.replacement for item in menu.items[1:end-1]] == ["tea", "the"]
        @test accept_completion(inside, menu).text == "a tea cat"

        # At the word's end it is still being typed: no menu.
        @test completion_menu(EditorState(inside; cursor=CursorPosition(1, 6)), source) === nothing

        # A press on the menu's second row takes that entry, as Tab would.
        Fugl.render_headless(width=200.0f0, height=100.0f0) do
            style = Fugl.CompletionMenuStyle()
            placement = Fugl.CompletionPlacement(10.0f0, 20.0f0, 16.0f0, 0.0f0, 100.0f0)
            corner = Fugl.completion_menu_corner(inside, menu, Fugl.get_font(style.text_style), 14, placement)
            layout = Fugl.completion_menu_layout(menu, style, corner[1], corner[2])
            second_row = Point2f(corner[1] + 5, corner[2] + style.border_width + 1.5f0 * layout.row_height)
            pressed = Fugl.completion_menu_press(inside, source, style, Fugl.get_font(style.text_style), 14, placement,
                second_row)
            @test pressed.text == "a the cat"

            # Moving onto the second row chooses it; a key moves on from there, and the pointer resting
            # where it was does not take the choice back.
            font = Fugl.get_font(style.text_style)
            hovered = Fugl.completion_menu_hover(inside, source, style, font, 14, placement, second_row)
            @test completion_menu(hovered, source).selected == 2
            keyed = Fugl.completion_key(hovered, source, Fugl.KeyEvent(Int32(Fugl.GLFW.KEY_DOWN), Int32(0), Int32(Fugl.GLFW.PRESS), Int32(0)))
            @test Fugl.completion_menu_hover(keyed, source, style, font, 14, placement, second_row) === nothing
            return Fugl.Empty()
        end

        learnt = accept_completion(inside, Fugl.CompletionMenu(menu.columns, menu.items, length(menu.items)))
        @test learnt.text == "a teh cat"
        @test !misspelled(checker, "teh")
        @test completion_menu(learnt, source) === nothing
    end
end
