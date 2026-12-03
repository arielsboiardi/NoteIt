#if os(macOS)
import AppKit
import PDFKit

/// A PDF open in a tab. Changes are saved back to the file automatically, except in
/// digitally signed files: saving one breaks its signatures, so that only happens when
/// the user asks for it.
final class OpenDocument: ObservableObject, Identifiable {
    let id = UUID()
    let url: URL
    let editor: EditorState
    let undoManager = UndoManager()

    @Published private(set) var hasUnsavedChanges = false
    @Published private(set) var saveError: String?

    /// The file has digital signatures that no save of ours has broken yet. While true,
    /// changes are only written when the user confirms it (⌘S, or when closing or quitting).
    @Published private(set) var protectsSignatures: Bool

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
        protectsSignatures = SignedPDF.isSigned(data)
        editor = EditorState(document: pdf)
        editor.undoManager = undoManager
        editor.onChange = { [weak self] in self?.didEdit() }
    }

    private func didEdit() {
        hasUnsavedChanges = true
        guard !protectsSignatures else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.writeChanges() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autosaveDelay, execute: work)
    }

    /// ⌘S: writes changes to the file now, if there are any. In a signed file, asks first.
    func save() {
        guard hasUnsavedChanges else { return }
        if protectsSignatures {
            let alert = signatureAlert(
                message: "Save changes to “\(title)”?",
                buttons: ["Save Anyway", "Cancel"])
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        writeChanges()
    }

    /// Before the tab closes or the app quits: saves changes, or in a signed file asks
    /// what to do with them. Returns false if the user cancelled.
    func saveBeforeClosing() -> Bool {
        guard hasUnsavedChanges else { return true }
        guard protectsSignatures else {
            writeChanges()
            return true
        }
        let alert = signatureAlert(
            message: "Do you want to save the changes to “\(title)”?",
            buttons: ["Save Anyway", "Don't Save", "Cancel"])
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            writeChanges()
            return true
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private func signatureAlert(message: String, buttons: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = "This document is digitally signed. Saving any change makes "
            + "its signatures invalid, so changes to it aren't saved automatically."
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert
    }

    private func writeChanges() {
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
            // The signatures are now broken, so later saves can't do further harm.
            protectsSignatures = false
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

    /// Gives up file access. Call when the tab closes, after `saveBeforeClosing()`.
    func close() {
        if scopedAccess { url.stopAccessingSecurityScopedResource() }
    }
}
#endif
