import SwiftUI
import PDFKit

/// All pages in a grid: select, rotate and delete pages; double-click to open one.
struct PageOverview: View {
    @ObservedObject var editor: EditorState
    /// Height of floating chrome over the top (the Mac toolbar); the grid scrolls under it.
    var topInset: CGFloat = 0
    @State private var selection: Set<Int> = []
    @State private var anchor: Int?

    var body: some View {
        // The header is an island too: the grid scrolls up underneath it and the toolbar.
        ZStack(alignment: .top) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 28)], spacing: 28) {
                    ForEach(0..<editor.pageCount, id: \.self) { index in
                        let page = editor.document.page(at: index)
                        ThumbnailCell(
                            page: page,
                            label: "\(index + 1)",
                            isSelected: selection.contains(index),
                            revision: editor.revision,
                            maxWidth: 170,
                            annotationCount: page?.annotations.filter(\.isUserAnnotation).count ?? 0
                        )
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { open(index) }
                        .onTapGesture { click(index) }
                        .contextMenu {
                            Button("Open Page") { open(index) }
                            Divider()
                            Button("Rotate Left") { editor.rotatePages(targets(for: index), by: -90) }
                            Button("Rotate Right") { editor.rotatePages(targets(for: index), by: 90) }
                            Divider()
                            Button("Delete", role: .destructive) { delete(targets(for: index)) }
                                .disabled(targets(for: index).count >= editor.pageCount)
                        }
                    }
                }
                .padding(28)
            }
            .contentMargins(.top, headerTop + Self.headerHeight, for: .scrollContent)
            .contentMargins(.top, headerTop + Self.headerHeight + 4, for: .scrollIndicators)
            // The window draws under its title bar, and a scroll view's content would
            // otherwise run up over the tab strip when scrolled.
            .clipped()
            .background(Theme.canvas)
            .onTapGesture { selection = [] }

            header
                .padding(.horizontal, Theme.islandMargin)
                .padding(.top, headerTop)
        }
        .background(Theme.canvas)
        #if os(macOS)
        .focusable()
        .focusEffectDisabled()
        .onDeleteCommand { delete(Array(selection)) }
        .onExitCommand { editor.showsPageOverview = false }
        #endif
        .onChange(of: editor.pageCount) { _, count in selection = selection.filter { $0 < count } }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text(selection.isEmpty ? "\(editor.pageCount) pages" : "\(selection.count) of \(editor.pageCount) selected")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Spacer()
            Button { editor.rotatePages(sorted, by: -90) } label: {
                Label("Rotate Left", systemImage: "rotate.left")
            }
            .buttonStyle(.chrome)
            .disabled(selection.isEmpty)

            Button { editor.rotatePages(sorted, by: 90) } label: {
                Label("Rotate Right", systemImage: "rotate.right")
            }
            .buttonStyle(.chrome)
            .disabled(selection.isEmpty)

            Button { delete(sorted) } label: {
                Label("Delete", systemImage: "trash")
            }
            .buttonStyle(.chrome)
            .disabled(selection.isEmpty || selection.count >= editor.pageCount)

            Separator(vertical: true).frame(height: 16).padding(.horizontal, 6)

            Button("Done") { editor.showsPageOverview = false }
                .buttonStyle(.chrome(active: true))
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 10)
        .frame(height: Self.headerHeight)
        .island()
    }

    private static let headerHeight: CGFloat = 46
    private var headerTop: CGFloat { max(topInset, 8) }

    private var sorted: [Int] { selection.sorted() }

    /// The pages a context-menu action applies to: the selection if the page is in it.
    private func targets(for index: Int) -> [Int] {
        selection.contains(index) ? sorted : [index]
    }

    private func click(_ index: Int) {
        #if os(macOS)
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.contains(index) { selection.remove(index) } else { selection.insert(index) }
            anchor = index
            return
        }
        if flags.contains(.shift), let anchor {
            selection = Set(min(anchor, index)...max(anchor, index))
            return
        }
        selection = [index]
        #else
        if selection.contains(index) { selection.remove(index) } else { selection.insert(index) }
        #endif
        anchor = index
    }

    private func open(_ index: Int) {
        editor.showsPageOverview = false
        editor.go(toPage: index)
    }

    private func delete(_ indices: [Int]) {
        guard !indices.isEmpty, indices.count < editor.pageCount else { return }
        editor.deletePages(indices)
        selection = []
    }
}
