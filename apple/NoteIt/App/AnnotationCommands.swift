import SwiftUI

/// Menu bar commands (macOS, and iPad with a hardware keyboard).
struct AnnotationCommands: Commands {
    @FocusedObject private var editor: EditorState?

    var body: some Commands {
        CommandMenu("Annotate") {
            Button(editor?.mode == .annotate ? "Stop Annotating" : "Start Annotating") {
                guard let editor else { return }
                editor.mode = editor.mode == .annotate ? .read : .annotate
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .disabled(editor == nil)

            Divider()

            ForEach(AnnotationTool.annotateTools) { tool in
                if let key = tool.shortcut {
                    Button(tool.title) { editor?.toggle(tool) }
                        .keyboardShortcut(key, modifiers: [.command, .control])
                        .disabled(editor == nil)
                }
            }
        }

        CommandGroup(after: .sidebar) {
            Button("Toggle Sidebar") { editor?.showsSidebar.toggle() }
                // iPadOS puts its own "Show Sidebar" item on ⌃⌘S in the View menu
                // and throws at launch if another command uses the same keys.
                #if os(macOS)
                .keyboardShortcut("s", modifiers: [.command, .control])
                #else
                .keyboardShortcut("s", modifiers: [.command, .option])
                #endif
            Button("Page Overview") { editor?.showsPageOverview.toggle() }
                .keyboardShortcut("g", modifiers: [.command, .option])
            Divider()
            Button("Back") { editor?.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!(editor?.canGoBack ?? false))
            Button("Forward") { editor?.goForward() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!(editor?.canGoForward ?? false))
            #if os(macOS)
            Divider()
            Button("Hand Tool") { editor?.toggle(.hand) }
            Button("Loupe") { editor?.showsLoupe.toggle() }
                .keyboardShortcut("l", modifiers: [.command, .control])
            Button("Page Colors") { editor?.togglePageAppearance() }
                .keyboardShortcut("i", modifiers: [.command, .control])
            #endif
            Divider()
            Button("Zoom In") { editor?.zoom(by: 1.25) }
                .keyboardShortcut("+", modifiers: .command)
            Button("Zoom Out") { editor?.zoom(by: 0.8) }
                .keyboardShortcut("-", modifiers: .command)
            Button("Zoom to Fit") { editor?.zoomToFit() }
                .keyboardShortcut("0", modifiers: .command)
            Divider()
            ForEach(PageLayout.allCases) { layout in
                Toggle(layout.title, isOn: Binding(
                    get: { editor?.pageLayout == layout },
                    set: { if $0 { editor?.pageLayout = layout } }
                ))
                .keyboardShortcut(layout.shortcut, modifiers: [.command, .option])
                .disabled(editor == nil)
            }
            Divider()
        }

        CommandGroup(after: .textEditing) {
            Button("Find in Document") { editor?.beginSearch() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(editor == nil)
        }
    }
}
