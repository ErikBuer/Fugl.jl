# CodeEditor

``` @example TextBoxExample
using Fugl
using Fugl: Text
using Main.DocsPalette

# Create editor states for both components
code_editor_state = Ref(EditorState("""function hello_world()
    println("Hello, World!")
    return 42
end"""))

function MyApp()
    Card(
        "Code Editor with Syntax Highlighting:",
        CodeEditor(
            code_editor_state[];
            style=demo_code_editor(),
            on_state_change=(new_state) -> code_editor_state[] = new_state,
            on_change=(new_text) -> println("Optional hook. Code is now: ", new_text[1:min(20, length(new_text))], "...")
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "CodeEditor.svg", 812, 400);
nothing #hide
```

![Code Editor](CodeEditor.svg)

## Focus and Blur Events

``` @example FocusBlurCodeEditorExample
using Fugl
using Main.DocsPalette

focus_status = Ref("Click the code editor below")
code_editor_state = Ref(EditorState("""# Click here to focus
print("Hello World!")"""))

function MyApp()
    Card(
        focus_status[],
        CodeEditor(
            code_editor_state[];
            style=demo_code_editor(),
            on_state_change=(new_state) -> code_editor_state[] = new_state,
            on_focus=() -> focus_status[] = "🎯 Code editor is focused - start typing!",
            on_blur=() -> focus_status[] = "💤 Code editor lost focus - click to refocus"
        ),
        style=demo_card(),
        title_style=demo_title()
    )
end

screenshot(MyApp, "codeEditorFocusBlur.svg", 812, 350);
nothing #hide
```

![CodeEditor Focus/Blur Events](codeEditorFocusBlur.svg)
