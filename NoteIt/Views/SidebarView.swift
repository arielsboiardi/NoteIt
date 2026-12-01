import SwiftUI
import PDFKit

/// Left panel: page thumbnails, outline, annotation list and search.
struct SidebarView: View {
    @ObservedObject var editor: EditorState
    /// Called after navigating, so compact layouts can close the panel.
    var didNavigate: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(SidebarTab.allCases) { tab in
                    Button {
                        editor.sidebarTab = tab
                    } label: {
                        Image(systemName: tab.systemImage)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.chrome(active: editor.sidebarTab == tab))
                    .help(tab.title)
                }
            }
            .padding(6)

            Separator()

            Group {
                switch editor.sidebarTab {
                case .thumbnails: ThumbnailList(editor: editor, didNavigate: didNavigate)
                case .outline: OutlineList(editor: editor, didNavigate: didNavigate)
                case .annotations: AnnotationList(editor: editor, didNavigate: didNavigate)
                case .search: SearchPanel(editor: editor, didNavigate: didNavigate)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.panel)
    }
}

// MARK: - Pages

private struct ThumbnailList: View {
    @ObservedObject var editor: EditorState
    let didNavigate: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(0..<editor.pageCount, id: \.self) { index in
                        ThumbnailCell(
                            page: editor.document.page(at: index),
                            label: "\(index + 1)",
                            isSelected: index == editor.currentPageIndex,
                            revision: editor.revision,
                            maxWidth: 120
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            editor.go(toPage: index)
                            didNavigate()
                        }
                        .id(index)
                    }
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: editor.currentPageIndex) { _, index in
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(index, anchor: .center) }
            }
        }
    }
}

// MARK: - Outline

private struct OutlineList: View {
    @ObservedObject var editor: EditorState
    let didNavigate: () -> Void

    var body: some View {
        if let root = editor.document.outlineRoot, root.numberOfChildren > 0 {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    OutlineChildren(node: root, depth: 0, editor: editor, didNavigate: didNavigate)
                }
                .padding(.vertical, 6)
            }
        } else {
            EmptyPanel(systemImage: "list.bullet.indent", title: "No Outline",
                       message: "This document has no table of contents.")
        }
    }
}

private struct OutlineChildren: View {
    let node: PDFOutline
    let depth: Int
    let editor: EditorState
    let didNavigate: () -> Void

    var body: some View {
        ForEach(0..<node.numberOfChildren, id: \.self) { index in
            if let child = node.child(at: index) {
                OutlineRow(node: child, depth: depth, editor: editor, didNavigate: didNavigate)
            }
        }
    }
}

private struct OutlineRow: View {
    let node: PDFOutline
    let depth: Int
    let editor: EditorState
    let didNavigate: () -> Void
    @State private var expanded = false
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if node.numberOfChildren > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 12)
                        .contentShape(Rectangle())
                        .onTapGesture { expanded.toggle() }
                } else {
                    Spacer().frame(width: 12)
                }
                Text(node.label ?? "Untitled")
                    .font(.system(size: 12))
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let page = node.destination?.page {
                    Text("\(editor.document.index(for: page) + 1)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, CGFloat(depth) * 14 + 8)
            .padding(.trailing, 10)
            .padding(.vertical, 5)
            .background(hovering ? Theme.hover : .clear)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture {
                if let destination = node.destination {
                    editor.pdfView?.go(to: destination)
                    didNavigate()
                }
            }

            if expanded {
                OutlineChildren(node: node, depth: depth + 1, editor: editor, didNavigate: didNavigate)
            }
        }
    }
}

// MARK: - Annotations

private struct AnnotationList: View {
    @ObservedObject var editor: EditorState
    let didNavigate: () -> Void

    var body: some View {
        let _ = editor.revision // refresh after every change
        let groups = editor.annotationsByPage()
        if groups.isEmpty {
            EmptyPanel(systemImage: "highlighter", title: "No Annotations",
                       message: "Highlights, notes and drawings will appear here.")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(groups, id: \.pageIndex) { group in
                        Section {
                            ForEach(group.items) { item in
                                AnnotationRow(item: item,
                                              isSelected: editor.selectedAnnotation === item.annotation)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        editor.reveal(item.annotation)
                                        didNavigate()
                                    }
                                    .contextMenu {
                                        Button("Delete", role: .destructive) { editor.delete(item.annotation) }
                                    }
                            }
                        } header: {
                            HStack {
                                SectionLabel("Page \(group.pageIndex + 1)")
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Theme.panel)
                        }
                    }
                }
            }
        }
    }
}

private struct AnnotationRow: View {
    let item: EditorState.AnnotationItem
    let isSelected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(item.annotation.color.withAlphaComponent(1)))
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                Label(item.annotation.displayName, systemImage: item.annotation.systemImage)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if !item.text.isEmpty {
                    Text(item.text)
                        .font(.system(size: 12))
                        .lineLimit(4)
                }
                if item.annotation.isTextMarkup, let note = item.annotation.contents, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 12).italic())
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(isSelected ? Theme.selection : hovering ? Theme.hover : .clear)
        .onHover { hovering = $0 }
    }
}

// MARK: - Search

private struct SearchPanel: View {
    @ObservedObject var editor: EditorState
    let didNavigate: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search document", text: $editor.searchText)
                    .textFieldStyle(.plain)
                    .focused($focused)
                if !editor.searchText.isEmpty {
                    Button {
                        editor.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.separator))
            .padding(10)

            if editor.searchText.count < 2 {
                EmptyPanel(systemImage: "magnifyingglass", title: "Search",
                           message: "Find words and phrases in this document.")
            } else if editor.searchResults.isEmpty {
                EmptyPanel(systemImage: "magnifyingglass", title: "No Results",
                           message: "Nothing matches “\(editor.searchText)”.")
            } else {
                HStack {
                    SectionLabel("\(editor.searchResults.count) results")
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(editor.searchResults.enumerated()), id: \.offset) { _, result in
                            SearchResultRow(editor: editor, result: result)
                                .onTapGesture {
                                    editor.show(result)
                                    didNavigate()
                                }
                        }
                    }
                }
            }
        }
        .onAppear { focused = true }
        .onChange(of: editor.focusSearchToken) { _, _ in focused = true }
        .onChange(of: editor.searchText) { _, _ in editor.runSearch() }
    }
}

private struct SearchResultRow: View {
    let editor: EditorState
    let result: PDFSelection
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Page \(pageNumber)")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(context)
                .font(.system(size: 12))
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(hovering ? Theme.hover : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var pageNumber: Int {
        guard let page = result.pages.first else { return 0 }
        return editor.document.index(for: page) + 1
    }

    /// The match with the rest of its line.
    private var context: String {
        guard let extended = result.copy() as? PDFSelection else { return result.string ?? "" }
        extended.extendForLineBoundaries()
        return (extended.string ?? result.string ?? "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Shared

struct EmptyPanel: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
