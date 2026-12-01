import SwiftUI
import PDFKit

/// The note of an annotation, edited in a modal sheet.
struct NoteEditor: View {
    @ObservedObject var editor: EditorState
    let annotation: PDFAnnotation
    @State private var text: String
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    init(editor: EditorState, annotation: PDFAnnotation) {
        self.editor = editor
        self.annotation = annotation
        _text = State(initialValue: annotation.contents ?? "")
    }

    private var isStickyNote: Bool { annotation.subtypeName == "Text" }
    private var hadNote: Bool { !editor.note(of: annotation).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                PostItIcon(color: Color(annotation.color.withAlphaComponent(1)), size: 16)
                Text(isStickyNote ? "Note" : "Note on \(annotation.displayName)")
                    .font(.headline)
                Spacer()
                if let page = annotation.page {
                    Text("Page \(editor.document.index(for: page) + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // The marked text, for context.
            if annotation.isTextMarkup, let page = annotation.page {
                let quoted = EditorState.text(for: annotation, on: page)
                if !quoted.isEmpty {
                    Text("“\(quoted)”")
                        .font(.callout.italic())
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }

            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(6)
                .frame(minHeight: 140)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.field))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(focused ? Color.accentColor : Theme.separator))

            HStack {
                if hadNote || isStickyNote {
                    Button(isStickyNote ? "Delete Note" : "Remove Note", role: .destructive) {
                        if isStickyNote {
                            editor.delete(annotation)
                        } else {
                            editor.setNote("", of: annotation)
                        }
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Done") {
                    editor.setNote(text, of: annotation)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        #if os(macOS)
        .frame(width: 440)
        #else
        .presentationDetents([.medium, .large])
        #endif
        .onAppear { focused = true }
        .onDisappear { editor.noteEditorClosed(for: annotation) }
    }
}
