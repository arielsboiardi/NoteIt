import SwiftUI
import PDFKit

/// Right panel: properties of the selected annotation, else of the active tool, else document info.
struct InspectorPanel: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let annotation = editor.selectedAnnotation {
                    AnnotationProperties(editor: editor, annotation: annotation)
                        .id(ObjectIdentifier(annotation))
                } else if !editor.tool.isViewTool {
                    ToolProperties(editor: editor, tool: editor.tool)
                } else {
                    DocumentInfo(editor: editor)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.panel)
    }
}

// MARK: - Selected annotation

private struct AnnotationProperties: View {
    @ObservedObject var editor: EditorState
    let annotation: PDFAnnotation

    @State private var opacity: Double = 1
    @State private var width: Double = 1
    @State private var note = ""
    @FocusState private var noteFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                Image(systemName: annotation.systemImage)
                    .foregroundStyle(Color(annotation.color.withAlphaComponent(1)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(annotation.displayName)
                        .font(.system(size: 13, weight: .semibold))
                    if let page = annotation.page {
                        Text("Page \(editor.document.index(for: page) + 1)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Color")
                ColorDots(selection: MarkupColor.nearest(to: annotation.color)) { color in
                    editor.edit(annotation, actionName: "Change Color") {
                        $0.color = color.platformColor.withAlphaComponent($0.color.alphaValue)
                    }
                }
            }

            if annotation.supportsOpacity {
                LabeledSlider(title: "Opacity", value: $opacity, range: 0.1...1,
                              format: { "\(Int($0 * 100))%" }) { editing in
                    editing ? editor.beginLiveEdit(annotation) : editor.endLiveEdit(actionName: "Change Opacity")
                }
                .onChange(of: opacity) { _, value in
                    editor.liveEdit(annotation) {
                        $0.color = $0.color.withAlphaComponent(value)
                    }
                }
            }

            if annotation.supportsWidth {
                LabeledSlider(title: "Thickness", value: $width, range: 0.5...12,
                              format: { String(format: "%.1f pt", $0) }) { editing in
                    editing ? editor.beginLiveEdit(annotation) : editor.endLiveEdit(actionName: "Change Thickness")
                }
                .onChange(of: width) { _, value in
                    editor.liveEdit(annotation) { $0.setLineWidth(value) }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(annotation.subtypeName == "Text" ? "Note" : "Comment")
                TextEditor(text: $note)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .focused($noteFocused)
                    .padding(6)
                    .frame(minHeight: 110)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.field))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(noteFocused ? Color.accentColor : Theme.separator))
            }

            Button(role: .destructive) {
                editor.delete(annotation)
            } label: {
                Label("Delete \(annotation.displayName)", systemImage: "trash")
            }
            .buttonStyle(.chrome)
            .foregroundStyle(.red)
        }
        .onAppear(perform: load)
        .onChange(of: editor.revision) { _, _ in if !noteFocused { load() } }
        .onChange(of: editor.focusNoteToken) { _, _ in noteFocused = true }
        .onChange(of: noteFocused) { _, focused in if !focused { saveNote() } }
        .onDisappear(perform: saveNote)
        .task {
            // A note that was just placed: start typing straight away.
            if annotation.subtypeName == "Text", (annotation.contents ?? "").isEmpty { noteFocused = true }
        }
    }

    private func load() {
        opacity = Double(annotation.color.alphaValue)
        width = Double(annotation.lineWidth)
        note = annotation.contents ?? ""
    }

    private func saveNote() {
        guard annotation.page != nil, note != (annotation.contents ?? "") else { return }
        editor.edit(annotation, actionName: "Edit Note") { $0.contents = note }
    }
}

// MARK: - Active tool

private struct ToolProperties: View {
    @ObservedObject var editor: EditorState
    let tool: AnnotationTool

    var body: some View {
        let style = editor.style(for: tool)
        VStack(alignment: .leading, spacing: 20) {
            Label(tool.title, systemImage: tool.systemImage)
                .font(.system(size: 13, weight: .semibold))

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Color")
                ColorDots(selection: style.color) { color in
                    update { $0.color = color }
                }
            }

            if tool.usesOpacity {
                LabeledSlider(title: "Opacity",
                              value: Binding(get: { style.opacity }, set: { v in update { $0.opacity = v } }),
                              range: 0.1...1, format: { "\(Int($0 * 100))%" })
            }

            if tool.usesWidth {
                LabeledSlider(title: "Thickness",
                              value: Binding(get: { Double(style.width) }, set: { v in update { $0.width = v } }),
                              range: 0.5...12, format: { String(format: "%.1f pt", $0) })
            }

            Text(hint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func update(_ change: (inout ToolStyle) -> Void) {
        var style = editor.style(for: tool)
        change(&style)
        editor.setStyle(style, for: tool)
    }

    private var hint: String {
        switch tool {
        case .highlight, .underline, .strikeOut: "Select text to apply. Press Esc to put the tool down."
        case .ink: "Drag on the page to draw."
        case .note: "Click on the page to place a note."
        case .select, .hand: ""
        }
    }
}

// MARK: - Document info

private struct DocumentInfo: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        let attributes = editor.document.documentAttributes ?? [:]
        VStack(alignment: .leading, spacing: 20) {
            Text("Document")
                .font(.system(size: 13, weight: .semibold))

            VStack(alignment: .leading, spacing: 10) {
                row("Pages", "\(editor.pageCount)")
                row("Annotations", "\(editor.annotationCount)")
                row("Title", attributes[PDFDocumentAttribute.titleAttribute] as? String)
                row("Author", attributes[PDFDocumentAttribute.authorAttribute] as? String)
                row("Created with", attributes[PDFDocumentAttribute.creatorAttribute] as? String)
                row("PDF version", "\(editor.document.majorVersion).\(editor.document.minorVersion)")
            }
            .id(editor.revision)

            Text("Select an annotation to edit it, or switch to Annotate to pick a tool.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                SectionLabel(label)
                Text(value)
                    .font(.system(size: 12))
                    .textSelection(.enabled)
            }
        }
    }
}

// MARK: - Shared

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String
    var onEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel(title)
                Spacer()
                Text(format(value))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, onEditingChanged: onEditingChanged)
                .controlSize(.small)
        }
    }
}
