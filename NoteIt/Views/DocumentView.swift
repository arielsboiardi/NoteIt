import SwiftUI
import PDFKit

/// One document's editing UI: bars, sidebar, the PDF, page overview and properties panel.
struct DocumentView: View {
    @ObservedObject var editor: EditorState
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var isLocked = false
    @AppStorage("sidebarWidth") private var sidebarWidth: Double = SidebarSize.standard
    /// The width while the edge is being dragged (nil when not dragging).
    @State private var dragWidth: CGFloat?
    @State private var dragStartWidth: CGFloat = SidebarSize.standard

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
            #if os(macOS)
            TopBar(editor: editor)
            Separator()
            #endif

            HStack(spacing: 0) {
                // The page overview is already a view of all pages, so it takes the full width.
                if editor.showsSidebar && !isCompact && !editor.showsPageOverview {
                    SidebarView(editor: editor)
                        .frame(width: shownSidebarWidth)
                        .opacity(willCollapse ? 0.45 : 1)
                    Separator(vertical: true)
                        .overlay { sidebarResizeHandle }
                        .zIndex(1) // the handle reaches over the page area
                }

                ZStack {
                    PDFKitView(editor: editor)
                        #if os(iOS)
                        .overlay(PageAppearanceOverlay(appearance: editor.pageAppearance))
                        #endif
                        .overlay(CanvasOverlay(overlay: editor.overlay, editor: editor))
                    if editor.showsPageOverview {
                        PageOverview(editor: editor)
                    }
                }
                #if os(iOS)
                .overlay(alignment: .bottom) {
                    if editor.mode == .annotate && !editor.showsPageOverview {
                        AnnotatePalette(editor: editor)
                            .padding(.bottom, 20)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                #endif
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.canvas)
        .animation(.easeOut(duration: 0.15), value: editor.mode)

        #if os(macOS)
        .frame(minWidth: 860, minHeight: 520)
        #else
        .toolbar { TouchToolbar(editor: editor) }
        .animation(.snappy(duration: 0.3), value: editor.mode)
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

    // MARK: Sidebar resizing

    /// Dragged narrower than this, the sidebar closes when let go.
    private var willCollapse: Bool { (dragWidth ?? sidebarWidth) < SidebarSize.collapseBelow }

    private var shownSidebarWidth: CGFloat {
        let width = dragWidth ?? sidebarWidth
        return min(max(width, SidebarSize.minimum), SidebarSize.maximum)
    }

    /// An invisible strip over the sidebar's edge: drag to resize, or narrow it right down to close it.
    private var sidebarResizeHandle: some View {
        Color.clear
            .frame(width: 9)
            .contentShape(Rectangle())
            #if os(macOS)
            .pointerStyle(.columnResize)
            #endif
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if dragWidth == nil { dragStartWidth = shownSidebarWidth }
                        dragWidth = dragStartWidth + value.translation.width
                    }
                    .onEnded { _ in
                        if willCollapse {
                            // Closed, and back to the standard width for next time.
                            editor.showsSidebar = false
                            sidebarWidth = SidebarSize.standard
                        } else {
                            sidebarWidth = shownSidebarWidth
                        }
                        dragWidth = nil
                    }
            )
            .onTapGesture(count: 2) { sidebarWidth = SidebarSize.standard }
            .help("Drag to resize the sidebar; drag it narrow to close it")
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

private enum SidebarSize {
    static let standard: CGFloat = 232
    static let minimum: CGFloat = 180
    static let maximum: CGFloat = 520
    static let collapseBelow: CGFloat = 130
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
