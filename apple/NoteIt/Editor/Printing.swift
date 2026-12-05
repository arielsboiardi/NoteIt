import PDFKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// File ▸ Print: the pages as they are on screen, annotations included unless the user
/// leaves them out, in their own colours (not the reading page colours). The system's
/// print dialog also saves a flattened PDF: "Save as PDF" on the Mac, "Save to Files" on
/// iPhone and iPad.
enum Printing {
    #if os(macOS)
    /// The print panel has an "Annotations" checkbox, as Preview's "Show Markup".
    static func print(_ document: PDFDocument, title: String, in window: NSWindow?) {
        // A copy, so leaving annotations out never touches the document.
        guard let data = document.dataRepresentation(), let copy = PDFDocument(data: data) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        guard let operation = copy.printOperation(for: info, scalingMode: .pageScaleDownToFit,
                                                   autoRotate: true) else { return }
        operation.jobTitle = title
        let options = AnnotationsOption(document: copy)
        operation.printPanel.options.insert([.showsPreview, .showsPaperSize, .showsOrientation, .showsScaling])
        operation.printPanel.addAccessoryController(options)
        if let window {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
    }
    #else
    static func print(_ document: PDFDocument, title: String, annotations: Bool = true) {
        guard let data = flattened(document, annotations: annotations) else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = title
        info.outputType = .general
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = data
        controller.present(animated: true)
    }
    #endif

    /// A copy of the document with its annotations drawn into the pages (or, with
    /// `annotations: false`, left out), which have none.
    static func flattened(_ document: PDFDocument, annotations: Bool = true) -> Data? {
        if annotations {
            return document.dataRepresentation(options: [PDFDocumentWriteOption.burnInAnnotationsOption: true])
        }
        guard let data = document.dataRepresentation(), let copy = PDFDocument(data: data) else { return nil }
        _ = removeAnnotations(from: copy)
        return copy.dataRepresentation(options: [PDFDocumentWriteOption.burnInAnnotationsOption: true])
    }

    /// Takes the user's annotations (not links or form fields) off every page, and says
    /// what was taken from where. Burning in draws even an annotation set not to print.
    static func removeAnnotations(from document: PDFDocument) -> [(PDFPage, PDFAnnotation)] {
        var removed: [(PDFPage, PDFAnnotation)] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            for annotation in page.annotations
            where annotation.isUserAnnotation || annotation.subtypeName == "Popup" {
                removed.append((page, annotation))
                page.removeAnnotation(annotation)
            }
        }
        return removed
    }
}

#if os(macOS)
/// The "Annotations" checkbox in the print panel. Unticked, the copy being printed loses
/// its annotations; ticked again, they're put back.
private final class AnnotationsOption: NSViewController, NSPrintPanelAccessorizing {
    static let key = "printsAnnotations"

    private let document: PDFDocument
    /// What was removed, per page, to put back.
    private var removed: [(PDFPage, PDFAnnotation)] = []

    @objc dynamic var printsAnnotations: Bool {
        didSet {
            UserDefaults.standard.set(printsAnnotations, forKey: Self.key)
            apply()
        }
    }

    init(document: PDFDocument) {
        self.document = document
        printsAnnotations = UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
        super.init(nibName: nil, bundle: nil)
        title = "Annotations"
        apply()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        let checkbox = NSButton(checkboxWithTitle: "Print annotations", target: self, action: #selector(toggled(_:)))
        checkbox.state = printsAnnotations ? .on : .off
        let stack = NSStackView(views: [checkbox])
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 20, bottom: 8, right: 20)
        stack.alignment = .leading
        view = stack
    }

    @objc private func toggled(_ sender: NSButton) {
        printsAnnotations = sender.state == .on
    }

    private func apply() {
        if printsAnnotations {
            for (page, annotation) in removed { page.addAnnotation(annotation) }
            removed = []
        } else if removed.isEmpty {
            removed = Printing.removeAnnotations(from: document)
        }
    }

    func localizedSummaryItems() -> [[NSPrintPanel.AccessorySummaryKey: String]] {
        [[.itemName: "Annotations", .itemDescription: printsAnnotations ? "Printed" : "Not printed"]]
    }

    func keyPathsForValuesAffectingPreview() -> Set<String> { [#keyPath(printsAnnotations)] }
}
#endif
