import SwiftUI
import PDFKit

/// One document's editing UI: bars, sidebar, the PDF, page overview and properties panel.
struct DocumentView: View {
    @ObservedObject var editor: EditorState
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var isLocked = false

    var body: some View {
        Group {
            if isLocked {
                UnlockView(document: editor.document) { isLocked = false }
            } else {
                editorBody
            }
        }
        .onAppear { isLocked = editor.document.isLocked }
        .focusedSceneObject(editor)
    }

    /// On iPhone the side panels open as sheets instead of columns.
    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    private var editorBody: some View {
        VStack(spacing: 0) {
            TopBar(editor: editor)
            Separator()

            HStack(spacing: 0) {
                // The page overview is already a view of all pages, so it takes the full width.
                if editor.showsSidebar && !isCompact && !editor.showsPageOverview {
                    SidebarView(editor: editor)
                        .frame(width: 232)
                    Separator(vertical: true)
                }

                ZStack {
                    PDFKitView(editor: editor)
                        .overlay(CanvasOverlay(overlay: editor.overlay, editor: editor))
                    if editor.showsPageOverview {
                        PageOverview(editor: editor)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.canvas)
        .animation(.easeOut(duration: 0.15), value: editor.mode)
        .sheet(item: Binding(
            get: { editor.noteEditingAnnotation.map(AnnotationRef.init) },
            set: { editor.noteEditingAnnotation = $0?.annotation }
        )) { ref in
            NoteEditor(editor: editor, annotation: ref.annotation)
        }
        #if os(macOS)
        .frame(minWidth: 860, minHeight: 520)
        #else
        .sheet(isPresented: compactBinding(\.showsSidebar)) {
            SidebarView(editor: editor) { editor.showsSidebar = false }
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $editor.showsDocumentInfo) {
            NavigationStack {
                DocumentInfoView(editor: editor)
                    .navigationTitle("Document Info")
                    .toolbar { Button("Done") { editor.showsDocumentInfo = false } }
            }
        }
        #endif
    }

    #if os(iOS)
    private func compactBinding(_ keyPath: ReferenceWritableKeyPath<EditorState, Bool>) -> Binding<Bool> {
        Binding(
            get: { isCompact && editor[keyPath: keyPath] },
            set: { editor[keyPath: keyPath] = $0 }
        )
    }
    #endif
}

/// Shown for password-protected PDFs until they are unlocked.
private struct UnlockView: View {
    let document: PDFDocument
    let onUnlock: () -> Void
    @State private var password = ""
    @State private var failed = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.doc")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
            Text("This document is password protected")
                .font(.headline)
            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .onSubmit(unlock)
            if failed {
                Text("Incorrect password").foregroundStyle(.red).font(.callout)
            }
            Button("Unlock", action: unlock)
                .keyboardShortcut(.defaultAction)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.panel)
    }

    private func unlock() {
        if document.unlock(withPassword: password) {
            onUnlock()
        } else {
            failed = true
        }
    }
}

#if os(iOS)
/// iOS: a document opened from the system document browser.
struct DocumentScreen: View {
    @StateObject private var editor: EditorState
    @Environment(\.undoManager) private var undoManager

    init(document: PDFFileDocument) {
        _editor = StateObject(wrappedValue: EditorState(document: document.pdf))
    }

    var body: some View {
        DocumentView(editor: editor)
            .onAppear { editor.undoManager = undoManager }
            .onChange(of: undoManager) { _, newValue in editor.undoManager = newValue }
    }
}
#endif

/// Makes an annotation usable with `.sheet(item:)`.
private struct AnnotationRef: Identifiable {
    let annotation: PDFAnnotation
    var id: ObjectIdentifier { ObjectIdentifier(annotation) }
}
