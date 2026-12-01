#if os(macOS)
import Foundation
import PDFKit

/// A PDF open in a tab. Changes are saved back to the file automatically.
final class OpenDocument: ObservableObject, Identifiable {
    let id = UUID()
    let url: URL
    let editor: EditorState
    let undoManager = UndoManager()

    @Published private(set) var hasUnsavedChanges = false
    @Published private(set) var saveError: String?

    var title: String { url.deletingPathExtension().lastPathComponent }

    /// Whether we started security-scoped access (files reopened from bookmarks).
    private let scopedAccess: Bool
    private var pendingSave: DispatchWorkItem?
    private static let autosaveDelay: TimeInterval = 2

    init(url: URL, scopedAccess: Bool) throws {
        // Read into memory rather than letting PDFKit map the file, so we can
        // safely write the file back while the document is open.
        let data = try Data(contentsOf: url)
        guard let pdf = PDFDocument(data: data) else { throw CocoaError(.fileReadCorruptFile) }
        self.url = url
        self.scopedAccess = scopedAccess
        editor = EditorState(document: pdf)
        editor.undoManager = undoManager
        editor.onChange = { [weak self] in self?.didEdit() }
    }

    private func didEdit() {
        hasUnsavedChanges = true
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autosaveDelay, execute: work)
    }

    /// Writes changes to the file now, if there are any.
    func save() {
        pendingSave?.cancel()
        pendingSave = nil
        guard hasUnsavedChanges else { return }
        guard let data = editor.document.dataRepresentation() else {
            saveError = "The document couldn't be converted to PDF data."
            return
        }
        do {
            try Self.write(data, to: url)
            hasUnsavedChanges = false
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    /// Safe save: write a temporary copy, then swap it in. If the sandbox doesn't allow
    /// that for this location, write the file in place.
    private static func write(_ data: Data, to url: URL) throws {
        let fileManager = FileManager.default
        do {
            let directory = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                appropriateFor: url, create: true)
            defer { try? fileManager.removeItem(at: directory) }
            let temporary = directory.appendingPathComponent(url.lastPathComponent)
            try data.write(to: temporary)
            _ = try fileManager.replaceItemAt(url, withItemAt: temporary)
        } catch {
            try data.write(to: url)
        }
    }

    /// Saves and gives up file access. Call when the tab closes.
    func close() {
        save()
        if scopedAccess { url.stopAccessingSecurityScopedResource() }
    }
}
#endif
