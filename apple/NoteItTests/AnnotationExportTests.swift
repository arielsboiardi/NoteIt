import XCTest
import PDFKit
import CoreText

/// Export Annotations: the Markdown list and the proof PDF (each page on a wider page, its
/// annotations written out in the margin). The documents are made here, never read from
/// disk.
final class AnnotationExportTests: XCTestCase {

    override func setUp() {
        super.setUp()
        StickyNoteDrawing.install()
    }

    // MARK: Entries and Markdown

    func testProofreadingMarksReadAsEdits() throws {
        let document = try Self.proofDocument()
        let entries = AnnotationExport.entries(in: document)
        XCTAssertEqual(entries.map(\.kind), [.replace, .delete, .insert, .highlight, .note])
        XCTAssertEqual(entries.map(\.number), [1, 2, 3, 4, 5])

        XCTAssertEqual(entries[0].marked, "teh")
        XCTAssertEqual(entries[0].text, "the")
        XCTAssertEqual(entries[1].marked, "very very")
        XCTAssertEqual(entries[2].text, "not")
        XCTAssertEqual(entries[2].before, "is")
        XCTAssertEqual(entries[2].after, "good")
        XCTAssertEqual(entries[3].marked, "Pack my box")
        XCTAssertEqual(entries[3].comment, "Check the quote")
        XCTAssertEqual(entries[4].comment, "Rewrite this paragraph\nfor clarity")
    }

    func testMarkdownListsEachPageWithTheMarginNumbers() throws {
        let document = try Self.proofDocument(pages: 2)
        let markdown = AnnotationExport.markdown(for: document, title: "Draft")
        XCTAssertEqual(markdown, """
        # Draft: annotations

        ## Page 1

        1. **Replace** “teh” → “the”
        2. **Delete** “very very”
        3. **Insert** “not” after “is”
        4. **Highlight** “Pack my box”\\
           Check the quote
        5. **Note**\\
           Rewrite this paragraph\\
           for clarity

        ## Page 2

        6. **Replace** “teh” → “the”
        7. **Delete** “very very”
        8. **Insert** “not” after “is”
        9. **Highlight** “Pack my box”\\
           Check the quote
        10. **Note**\\
            Rewrite this paragraph\\
            for clarity

        """)
    }

    func testMarkdownEscapesFormatting() {
        XCTAssertEqual(AnnotationExport.escaped("a*b_c `d` [e]"), "a\\*b\\_c \\`d\\` \\[e\\]")
    }

    func testDrawingsWithoutANoteAreLeftOut() throws {
        let document = try Self.proofDocument()
        let page = try XCTUnwrap(document.page(at: 0))
        let ink = PDFAnnotation(bounds: CGRect(x: 300, y: 100, width: 50, height: 50), forType: .ink, withProperties: nil)
        page.addAnnotation(ink)
        XCTAssertEqual(AnnotationExport.entries(in: document).count, 5)
        ink.contents = "Arrow here"
        XCTAssertEqual(AnnotationExport.entries(in: document).count, 6)
    }

    // MARK: Proof PDF

    func testProofPutsEachPageBesideItsNotes() throws {
        let document = try Self.proofDocument(pages: 2)
        let before = Self.summary(of: document)
        let data = try XCTUnwrap(AnnotationExport.marginPDF(for: document, title: "Draft"))
        try Self.keep(data, as: "proof.pdf")
        let proof = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(proof.pageCount, 2)
        let page = try XCTUnwrap(proof.page(at: 0))
        let size = page.bounds(for: .mediaBox).size
        XCTAssertEqual(size.width, 612 + AnnotationExport.Layout.marginWidth(forPageWidth: 612))
        XCTAssertEqual(size.height, 792)
        // The page's own text, and the edits in the margin.
        let text = try XCTUnwrap(page.string)
        XCTAssertTrue(text.contains("The quick brown fox jumps over teh lazy dog"))
        for word in ["REPLACE", "DELETE", "INSERT", "HIGHLIGHT", "NOTE", "Check the quote", "for clarity", "after “is”"] {
            XCTAssertTrue(text.contains(word), "margin has \(word)")
        }
        // The margin text is beside the page, not on it.
        let margin = try XCTUnwrap(page.selection(for: CGRect(x: 612, y: 0, width: size.width - 612, height: 792))?.string)
        XCTAssertTrue(margin.contains("REPLACE"))
        XCTAssertFalse(margin.contains("quick brown"))
        // The proof has no annotations of its own: they're drawn.
        XCTAssertTrue(page.annotations.filter(\.isUserAnnotation).isEmpty)
        // And the document is as it was.
        XCTAssertEqual(Self.summary(of: document), before)
    }

    func testNotesThatDontFitContinueOnTheNextPage() throws {
        let document = try Self.textDocument(lines: Self.lines)
        let page = try XCTUnwrap(document.page(at: 0))
        let long = String(repeating: "A long comment that needs several lines in the margin. ", count: 4)
        for i in 0..<30 {
            let note = PDFAnnotation(bounds: CGRect(x: 40, y: 700 - CGFloat(i) * 3, width: 20, height: 20),
                                     forType: .text, withProperties: nil)
            note.contents = "Note \(i + 1). " + long
            page.addAnnotation(note)
        }
        let data = try XCTUnwrap(AnnotationExport.marginPDF(for: document))
        try Self.keep(data, as: "overflow.pdf")
        let proof = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThan(proof.pageCount, 1)
        let first = try XCTUnwrap(proof.page(at: 0)?.string)
        XCTAssertTrue(first.contains("more on the next page"))
        let second = try XCTUnwrap(proof.page(at: 1)?.string)
        XCTAssertTrue(second.contains("Page 1: notes continued"))
        // Every note is somewhere, once.
        let all = (0..<proof.pageCount).compactMap { proof.page(at: $0)?.string }.joined(separator: "\n")
        for i in 1...30 {
            XCTAssertEqual(all.components(separatedBy: "Note \(i). ").count - 1, 1, "note \(i)")
        }
    }

    /// A turned page is shown turned, as on screen, and its notes are measured from it.
    func testRotatedPagesAreDrawnAsShown() throws {
        for rotation in [0, 90, 180, 270] {
            let document = try XCTUnwrap(PDFDocument(data: Self.squarePDF()))
            let page = try XCTUnwrap(document.page(at: 0))
            page.rotation = rotation
            let (size, transform) = AnnotationExport.displayGeometry(of: page)
            XCTAssertEqual(size, rotation % 180 == 0 ? CGSize(width: 300, height: 200) : CGSize(width: 200, height: 300))
            let data = try XCTUnwrap(AnnotationExport.marginPDF(for: document))
            let proofDocument = try XCTUnwrap(PDFDocument(data: data))
            let proof = try XCTUnwrap(proofDocument.page(at: 0))
            // The black square (page space 20…60, 20…60) lands where the transform says.
            let square = CGRect(x: 20, y: 20, width: 40, height: 40).applying(transform)
            let image = try Self.raster(proof)
            XCTAssertLessThan(image.gray(at: CGPoint(x: square.midX, y: square.midY)), 0.2, "rotation \(rotation)")
            let elsewhere = CGPoint(x: size.width - square.midX, y: size.height - square.midY)
            XCTAssertGreaterThan(image.gray(at: elsewhere), 0.8, "rotation \(rotation)")
        }
    }

    // MARK: Printing

    #if os(macOS)
    /// The print panel's "Notes in margin" turns the copy being printed into the proof
    /// after the print operation is made, and back.
    func testPrintingWithNotesInMargin() throws {
        let source = try Self.proofDocument()
        let copy = try XCTUnwrap(source.dataRepresentation().flatMap(PDFDocument.init(data:)))
        ReplaceLinks.linkPairs(in: copy)
        let pages = Printing.MarginPages(document: copy)
        XCTAssertTrue(pages.apply(true))
        XCTAssertEqual(copy.page(at: 0)?.bounds(for: .mediaBox).width,
                       612 + AnnotationExport.Layout.marginWidth(forPageWidth: 612))
        XCTAssertTrue(copy.page(at: 0)?.string?.contains("REPLACE") == true)

        // Printed to a file, as Save as PDF would.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("print-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let info = NSPrintInfo()
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        let operation = try XCTUnwrap(copy.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: true))
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        XCTAssertTrue(operation.run())
        let printed = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertTrue(printed.page(at: 0)?.string?.contains("REPLACE") == true)

        XCTAssertFalse(pages.apply(false))
        XCTAssertEqual(copy.page(at: 0)?.bounds(for: .mediaBox).width, 612)
        XCTAssertEqual(AnnotationExport.entries(in: copy).count, 5)
    }
    #endif

    // MARK: Documents

    /// Each page's size and annotations, to see a document is unchanged.
    static func summary(of document: PDFDocument) -> [String] {
        (0..<document.pageCount).compactMap { document.page(at: $0) }.map { page in
            "\(page.bounds(for: .mediaBox)) " + page.annotations.map { "\($0.subtypeName) \($0.bounds) \($0.contents ?? "")" }
                .joined(separator: "; ")
        }
    }

    static let lines = [
        "The quick brown fox jumps over teh lazy dog.",
        "This sentence is very very long and verbose.",
        "The weather is good today, and the sky is clear.",
        "Pack my box with five dozen liquor jugs.",
        "Sphinx of black quartz, judge my vow.",
    ]

    /// Pages of `lines`, each with: a Replace (teh → the), a Delete (very very), an Insert
    /// (not, after "is"), a highlight with a note, and a sticky note.
    static func proofDocument(pages: Int = 1) throws -> PDFDocument {
        let document = try textDocument(lines: lines, pages: pages)
        for index in 0..<pages {
            let page = try XCTUnwrap(document.page(at: index))
            let red = PlatformColor.systemRed

            let strike = try markup(.strikeOut, "teh", on: page, color: red)
            let caretBounds = try XCTUnwrap(AnnotationFactory.replaceCaretBounds(after: strike, on: page))
            let caret = AnnotationFactory.caret(bounds: caretBounds, replace: true, color: red)
            caret.contents = "the"
            page.addAnnotation(caret)
            AnnotationFactory.link(strike, to: caret)

            _ = try markup(.strikeOut, "very very", on: page, color: red)

            let isWord = try selection("is good", on: page)
            let line = isWord.bounds(for: page)
            let first = try selection("is", in: isWord, on: page)
            let insert = AnnotationFactory.caret(bounds: AnnotationFactory.caretBounds(at: first.maxX, line: line),
                                                 replace: false, color: .systemBlue)
            insert.contents = "not"
            page.addAnnotation(insert)

            let highlight = try markup(.highlight, "Pack my box", on: page, color: .systemYellow)
            highlight.contents = "Check the quote"

            let note = PDFAnnotation(bounds: CGRect(x: 520, y: 480, width: 20, height: 20), forType: .text, withProperties: nil)
            note.color = .systemOrange
            note.contents = "Rewrite this paragraph\r\nfor clarity"
            page.addAnnotation(note)
        }
        return document
    }

    private static func markup(_ subtype: PDFAnnotationSubtype, _ text: String, on page: PDFPage,
                               color: PlatformColor) throws -> PDFAnnotation {
        let found = try selection(text, on: page)
        let (_, annotation) = try XCTUnwrap(AnnotationFactory.markup(subtype, for: found, color: color).first)
        page.addAnnotation(annotation)
        return annotation
    }

    private static func selection(_ text: String, on page: PDFPage) throws -> PDFSelection {
        let document = try XCTUnwrap(page.document)
        return try XCTUnwrap(document.findString(text, withOptions: []).first { $0.pages.contains(page) })
    }

    /// The box of the first `word` characters of `selection`.
    private static func selection(_ word: String, in selection: PDFSelection, on page: PDFPage) throws -> CGRect {
        let box = selection.bounds(for: page)
        var first = page.characterIndex(at: CGPoint(x: box.minX + 1, y: box.midY))
        XCTAssertGreaterThanOrEqual(first, 0)
        // A space before it (the selection's box can start in one) has no height.
        while page.characterBounds(at: first).height < 1 { first += 1 }
        let rects = (0..<word.count).map { page.characterBounds(at: first + $0) }
        return rects.dropFirst().reduce(rects[0]) { $0.union($1) }
    }

    /// A Letter-size PDF with `lines` of 18 pt Helvetica on each of `pages` pages.
    static func textDocument(lines: [String], pages: Int = 1) throws -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGDataConsumer(data: data).flatMap { CGContext(consumer: $0, mediaBox: &box, nil) })
        let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
        for _ in 0..<pages {
            context.beginPDFPage(nil)
            for (index, line) in lines.enumerated() {
                let text = NSAttributedString(string: line, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                ])
                context.textPosition = CGPoint(x: 72, y: 700 - CGFloat(index) * 40)
                CTLineDraw(CTLineCreateWithAttributedString(text), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return try XCTUnwrap(PDFDocument(data: data as Data))
    }

    /// A 300 × 200 page with a black square at 20…60, 20…60.
    static func squarePDF() -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 300, height: 200)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 20, y: 20, width: 40, height: 40))
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    struct Raster {
        let pixels: [UInt8]
        let width: Int, height: Int
        /// Grey level at a point in page space (y up), 0 black … 1 white.
        func gray(at point: CGPoint) -> CGFloat {
            let x = min(max(Int(point.x), 0), width - 1), y = min(max(height - 1 - Int(point.y), 0), height - 1)
            return CGFloat(pixels[y * width + x]) / 255
        }
    }

    /// The page drawn at 1 pixel per point, in grey.
    static func raster(_ page: PDFPage) throws -> Raster {
        let size = page.bounds(for: .mediaBox).size
        let width = Int(size.width), height = Int(size.height)
        var pixels = [UInt8](repeating: 255, count: width * height)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                                  bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                                  bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            page.draw(with: .mediaBox, to: context)
        }
        return Raster(pixels: pixels, width: width, height: height)
    }

    /// Keeps an output to look at, when NOTEIT_EXPORT_PREVIEW names a folder.
    static func keep(_ data: Data, as name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["NOTEIT_EXPORT_PREVIEW"] else { return }
        try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }
}
