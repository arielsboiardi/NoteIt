import PDFKit

/// Keeps a Replace mark's two halves linked as the PDF standard links them, which PDFKit
/// can't do on its own.
///
/// ISO 32000 links the strikeout to its caret by reference: the strikeout's /IRT is the
/// caret (an indirect reference) and its /RT is /Group. PDFKit neither reads /IRT (it isn't
/// among an annotation's keys) nor writes one for a new annotation, and it drops /NM from
/// annotations of a new document. So:
///
/// - On open, `linkPairs(in:)` reads the links with Core Graphics' parser and marks each
///   pair in memory: the caret with `/NoteItCaret` and the strikeout with
///   `/NoteItReplacedBy`, both holding the caret's /NM.
/// - On save, `standardize(_:)` edits PDFKit's output: each marked strikeout gets
///   `/IRT <caret> R`, `/RT /Group` and `/IT /StrikeOutTextEdit`, its caret `/IT /Replace`,
///   every marked caret its /NM, and the markers go. (PDFKit writes those names itself,
///   but drops some of them, and /NM, when a page is copied to a new document.)
///
/// The markers never reach a file. Opening a document and pairing its marks isn't an
/// edit, so a file that isn't changed isn't written.
enum ReplaceLinks {
    static let caretMarker = "/NoteItCaret"
    static let strikeMarker = "/NoteItReplacedBy"

    // MARK: Open

    /// Marks every Replace pair of `document` (a strikeout whose /IRT is a caret, with /RT
    /// /Group), so the app treats each as one mark; and every caret, so it keeps its /NM.
    static func linkPairs(in document: PDFDocument) {
        guard let file = document.documentRef else { return }
        for index in 0..<document.pageCount {
            for caret in document.page(at: index)?.annotations ?? [] where caret.isCaret {
                let id = caret.annotationName ?? UUID().uuidString
                caret.setValue(id, forAnnotationKey: .annotationName)
                caret.setValue(id, forAnnotationKey: .noteItCaret)
            }
            guard let page = document.page(at: index), let filePage = file.page(at: index + 1),
                  let pageDictionary = filePage.dictionary else { continue }
            var annots: CGPDFArrayRef?
            guard CGPDFDictionaryGetArray(pageDictionary, "Annots", &annots), let annots else { continue }
            var used = Set<ObjectIdentifier>()
            for i in 0..<CGPDFArrayGetCount(annots) {
                var entry: CGPDFDictionaryRef?
                guard CGPDFArrayGetDictionary(annots, i, &entry), let strike = entry,
                      name(strike, "Subtype") == "StrikeOut", name(strike, "RT") == "Group" else { continue }
                var target: CGPDFDictionaryRef?
                guard CGPDFDictionaryGetDictionary(strike, "IRT", &target), let caret = target,
                      name(caret, "Subtype") == "Caret",
                      let strikeRect = rect(strike), let caretRect = rect(caret),
                      let strikeAnnotation = annotation(on: page, subtype: "StrikeOut", rect: strikeRect, except: used),
                      let caretAnnotation = annotation(on: page, subtype: "Caret", rect: caretRect, except: used)
                else { continue }
                used.insert(ObjectIdentifier(strikeAnnotation))
                used.insert(ObjectIdentifier(caretAnnotation))
                let id = caretAnnotation.annotationName ?? text(caret, "NM") ?? UUID().uuidString
                caretAnnotation.setValue(id, forAnnotationKey: .annotationName)
                caretAnnotation.setValue(id, forAnnotationKey: .noteItCaret)
                strikeAnnotation.setValue(id, forAnnotationKey: .noteItReplacedBy)
            }
        }
    }

    /// The annotation of `subtype` on `page` whose bounds are `rect` (as the file has it).
    private static func annotation(on page: PDFPage, subtype: String, rect: CGRect,
                                   except used: Set<ObjectIdentifier>) -> PDFAnnotation? {
        page.annotations.first { annotation in
            annotation.subtypeName == subtype && !used.contains(ObjectIdentifier(annotation))
                && abs(annotation.bounds.minX - rect.minX) < 0.5 && abs(annotation.bounds.minY - rect.minY) < 0.5
                && abs(annotation.bounds.maxX - rect.maxX) < 0.5 && abs(annotation.bounds.maxY - rect.maxY) < 0.5
        }
    }

    private static func name(_ dictionary: CGPDFDictionaryRef, _ key: String) -> String? {
        var value: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, key, &value), let value else { return nil }
        return String(cString: value)
    }

    private static func text(_ dictionary: CGPDFDictionaryRef, _ key: String) -> String? {
        var value: CGPDFStringRef?
        guard CGPDFDictionaryGetString(dictionary, key, &value), let value else { return nil }
        return CGPDFStringCopyTextString(value) as String?
    }

    private static func rect(_ dictionary: CGPDFDictionaryRef) -> CGRect? {
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, "Rect", &array), let array, CGPDFArrayGetCount(array) == 4
        else { return nil }
        var n = [CGPDFReal](repeating: 0, count: 4)
        for i in 0..<4 { guard CGPDFArrayGetNumber(array, i, &n[i]) else { return nil } }
        return CGRect(x: min(n[0], n[2]), y: min(n[1], n[3]), width: abs(n[2] - n[0]), height: abs(n[3] - n[1]))
    }

    // MARK: Save

    /// The document as PDF data with its Replace marks linked as the standard says.
    static func standardData(of document: PDFDocument) -> Data? {
        document.dataRepresentation().map(standardize)
    }

    /// Turns the in-memory markers in PDFKit's output into standard keys (see above).
    /// Data without markers comes back as it was. Should PDFKit ever write a file this
    /// can't edit safely (not one classic cross-reference table), or the result not open,
    /// the data comes back as PDFKit wrote it.
    static func standardize(_ data: Data) -> Data {
        guard data.range(of: Data(caretMarker.utf8)) != nil || data.range(of: Data(strikeMarker.utf8)) != nil,
              let table = CrossReference(data) else { return data }
        let annotations = table.annotationNumbers(in: data)

        // The objects holding a marker, and what each marker says.
        var carets: [String: (number: Int, generation: Int)] = [:]
        var objects: [Int: (span: Range<Int>, text: String, generation: Int)] = [:]
        var strikes: [(number: Int, id: String)] = []
        for marker in [caretMarker, strikeMarker] {
            var from = data.startIndex
            while let found = data.range(of: Data(marker.utf8), in: from..<data.endIndex) {
                from = found.upperBound
                guard let object = table.object(containing: found.lowerBound, in: data) else { return data }
                if objects[object.number] == nil { objects[object.number] = (object.span, object.text, object.generation) }
                guard let id = value(after: marker, in: object.text) else { return data }
                if marker == caretMarker {
                    // The caret a page lists (not a stray copy of it).
                    if annotations.contains(object.number) || carets[id] == nil {
                        carets[id] = (object.number, object.generation)
                    }
                } else {
                    strikes.append((object.number, id))
                }
            }
        }

        // The new text of each of those objects.
        var edits: [(span: Range<Int>, bytes: Data)] = []
        for (number, object) in objects {
            var text = removing(caretMarker, from: removing(strikeMarker, from: object.text))
            if let id = carets.first(where: { $0.value.number == number })?.key,
               text.range(of: #"/NM[\s(<]"#, options: .regularExpression) == nil {
                text = inserting(" /NM \(literal(id))", into: text)
            }
            if let id = strikes.first(where: { $0.number == number })?.id, let caret = carets[id] {
                text = removingEntry("IRT", from: text)
                text = removingEntry("RT", from: text)
                text = removingEntry("IT", from: text)
                text = inserting(" /IRT \(caret.number) \(caret.generation) R /RT /Group /IT /StrikeOutTextEdit", into: text)
            }
            // A Replace's caret.
            if let id = carets.first(where: { $0.value.number == number })?.key,
               strikes.contains(where: { $0.id == id }) {
                text = removingEntry("IT", from: text)
                text = inserting(" /IT /Replace", into: text)
            }
            guard !text.contains(caretMarker), !text.contains(strikeMarker),
                  let bytes = text.data(using: .isoLatin1) else { return data }
            edits.append((object.span, bytes))
        }
        guard let output = table.rewriting(data, with: edits),
              let check = CGDataProvider(data: output as CFData).flatMap(CGPDFDocument.init),
              check.numberOfPages == CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init)?.numberOfPages
        else { return data }
        return output
    }

    /// The string after `key` in an object's text: a literal (…) or a hex <…> string.
    private static func value(after key: String, in text: String) -> String? {
        guard let match = text.range(of: NSRegularExpression.escapedPattern(for: key) + #"\s*(\((?:[^()\\]|\\.)*\)|<[0-9A-Fa-f\s]*>)"#,
                                     options: .regularExpression) else { return nil }
        let token = text[match].drop(while: { $0 != "(" && $0 != "<" })
        if token.hasPrefix("<") {
            let hex = token.dropFirst().dropLast().filter { !$0.isWhitespace }
            var bytes: [UInt8] = []
            var index = hex.startIndex
            while index < hex.endIndex {
                let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
                guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
                bytes.append(byte)
                index = next
            }
            return decode(bytes)
        }
        var bytes: [UInt8] = []
        var escaped = false
        for scalar in token.dropFirst().dropLast().unicodeScalars {
            if escaped {
                bytes.append(UInt8(truncatingIfNeeded: scalar.value))
                escaped = false
            } else if scalar == "\\" {
                escaped = true
            } else {
                bytes.append(UInt8(truncatingIfNeeded: scalar.value))
            }
        }
        return decode(bytes)
    }

    /// A PDF text string's bytes: UTF-16 with a byte-order mark, or PDFDocEncoding (ASCII
    /// for the IDs written here).
    private static func decode(_ bytes: [UInt8]) -> String? {
        if bytes.starts(with: [0xFE, 0xFF]) { return String(bytes: bytes.dropFirst(2), encoding: .utf16BigEndian) }
        return String(bytes: bytes, encoding: .isoLatin1)
    }

    /// `key` and its string value taken out of an object's text.
    private static func removing(_ key: String, from text: String) -> String {
        text.replacingOccurrences(of: #"\s*"# + NSRegularExpression.escapedPattern(for: key)
                                      + #"\s*(\((?:[^()\\]|\\.)*\)|<[0-9A-Fa-f\s]*>)"#,
                                  with: "", options: .regularExpression)
    }

    /// The entry for `key` (a reference, a name or a string) taken out of an object's text.
    private static func removingEntry(_ key: String, from text: String) -> String {
        text.replacingOccurrences(of: #"\s*/"# + key + #"(?=[\s/(<])\s*(\d+\s+\d+\s+R|/[^\s/()<>\[\]]+|\((?:[^()\\]|\\.)*\))"#,
                                  with: "", options: .regularExpression)
    }

    /// `entry` added at the end of the object's dictionary (before its last ">>").
    private static func inserting(_ entry: String, into text: String) -> String {
        guard let end = text.range(of: ">>", options: .backwards) else { return text }
        return text.replacingCharacters(in: end.lowerBound..<end.lowerBound, with: entry + " ")
    }

    private static func literal(_ string: String) -> String {
        "(" + string.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "(", with: "\\(").replacingOccurrences(of: ")", with: "\\)") + ")"
    }
}

extension PDFAnnotationKey {
    /// On a caret, in memory only: its /NM (see `ReplaceLinks`).
    static let noteItCaret = PDFAnnotationKey(rawValue: ReplaceLinks.caretMarker)
}

/// A file's one classic cross-reference table (as PDFKit writes it): where each object
/// starts, and how to write the file again with some objects' text changed.
private struct CrossReference {
    struct Entry {
        let number: Int
        var offset: Int
        let generation: Int
        let inUse: Bool
    }

    /// Sections of the table: first object number and entries.
    private var sections: [(first: Int, entries: [Entry])] = []
    /// Where the table ("xref") starts, and where its trailer starts.
    private let tableOffset: Int
    private let trailerOffset: Int
    /// Objects in use, by where they start.
    private let starts: [Entry]

    init?(_ data: Data) {
        // The last "startxref" names where the table is.
        let tailStart = max(data.startIndex, data.endIndex - 1024)
        guard let keyword = data.range(of: Data("startxref".utf8), options: .backwards, in: tailStart..<data.endIndex),
              let tail = String(data: data[keyword.upperBound...], encoding: .isoLatin1),
              let offset = Int(tail.split(whereSeparator: { $0.isWhitespace }).first ?? ""),
              offset >= 0, offset < data.count,
              let text = String(data: data[(data.startIndex + offset)...], encoding: .isoLatin1),
              text.hasPrefix("xref"),
              let trailer = text.range(of: "trailer") else { return nil }
        tableOffset = offset
        trailerOffset = offset + text.distance(from: text.startIndex, to: trailer.lowerBound)
        // A file updated incrementally has more than one table: not PDFKit's output.
        let trailerText = text[trailer.lowerBound...].prefix(4096)
        guard !trailerText.contains("/Prev"), !trailerText.contains("/XRefStm") else { return nil }

        let tokens = text[text.index(text.startIndex, offsetBy: 4)..<trailer.lowerBound]
            .split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var i = 0
        while i + 1 < tokens.count {
            guard let first = Int(tokens[i]), let count = Int(tokens[i + 1]), i + 2 + count * 3 <= tokens.count
            else { return nil }
            i += 2
            var entries: [Entry] = []
            for k in 0..<count {
                guard let entryOffset = Int(tokens[i]), let generation = Int(tokens[i + 1]),
                      tokens[i + 2] == "n" || tokens[i + 2] == "f" else { return nil }
                entries.append(Entry(number: first + k, offset: entryOffset, generation: generation,
                                     inUse: tokens[i + 2] == "n"))
                i += 3
            }
            sections.append((first, entries))
        }
        guard i == tokens.count, !sections.isEmpty else { return nil }
        starts = sections.flatMap(\.entries).filter { $0.inUse && $0.offset > 0 }.sorted { $0.offset < $1.offset }
    }

    /// The object (number, generation, its bytes from "n g obj" to "endobj", their text)
    /// holding the byte at `position`. Nil if it's not an object's dictionary.
    func object(containing position: Int, in data: Data) -> (number: Int, generation: Int, span: Range<Int>, text: String)? {
        guard position < tableOffset, let entry = starts.last(where: { $0.offset <= position }),
              let end = data.range(of: Data("endobj".utf8), in: (data.startIndex + entry.offset)..<data.endIndex),
              position < end.lowerBound else { return nil }
        let span = entry.offset..<(end.upperBound - data.startIndex)
        guard let text = String(data: data[(data.startIndex + span.lowerBound)..<(data.startIndex + span.upperBound)],
                                encoding: .isoLatin1),
              text.hasPrefix("\(entry.number) \(entry.generation) obj"),
              text.range(of: #">>\s*stream[\r\n]"#, options: .regularExpression) == nil else { return nil }
        return (entry.number, entry.generation, span, text)
    }

    /// The numbers of the objects that pages list as their annotations (/Annots, an array
    /// or a reference to one).
    func annotationNumbers(in data: Data) -> Set<Int> {
        var numbers = Set<Int>()
        func references(in text: Substring) {
            guard let open = text.firstIndex(of: "["), let close = text[open...].firstIndex(of: "]") else { return }
            let tokens = text[text.index(after: open)..<close].split(whereSeparator: { $0.isWhitespace })
            var i = 0
            while i + 2 < tokens.count {
                if tokens[i + 2] == "R", let number = Int(tokens[i]) {
                    numbers.insert(number)
                    i += 3
                } else {
                    i += 1
                }
            }
        }
        var from = data.startIndex
        let key = Data("/Annots".utf8)
        while let found = data.range(of: key, in: from..<min(data.endIndex, data.startIndex + tableOffset)) {
            from = found.upperBound
            let end = min(data.endIndex, found.upperBound + 65536)
            guard let text = String(data: data[found.upperBound..<end], encoding: .isoLatin1) else { continue }
            let rest = text.drop(while: { $0.isWhitespace })
            if rest.hasPrefix("[") {
                references(in: rest)
            } else {
                // A reference to the array: "n g R".
                let tokens = rest.split(whereSeparator: { $0.isWhitespace }).prefix(3)
                guard tokens.count == 3, tokens[2].hasPrefix("R"), let number = Int(tokens[0]),
                      let entry = sections.flatMap(\.entries).first(where: { $0.number == number && $0.inUse }),
                      let arrayEnd = data.range(of: Data("endobj".utf8), in: (data.startIndex + entry.offset)..<data.endIndex),
                      let array = String(data: data[(data.startIndex + entry.offset)..<arrayEnd.lowerBound], encoding: .isoLatin1)
                else { continue }
                references(in: Substring(array))
            }
        }
        return numbers
    }

    /// `data` with each span (an object, from its offset) replaced, and the table rewritten
    /// for the new offsets. Nil if an edit isn't before the table.
    func rewriting(_ data: Data, with edits: [(span: Range<Int>, bytes: Data)]) -> Data? {
        let edits = edits.sorted { $0.span.lowerBound < $1.span.lowerBound }
        guard edits.allSatisfy({ $0.span.upperBound <= tableOffset }) else { return nil }
        for (a, b) in zip(edits, edits.dropFirst()) where a.span.upperBound > b.span.lowerBound { return nil }

        var output = Data()
        var position = 0
        for edit in edits {
            output.append(data[(data.startIndex + position)..<(data.startIndex + edit.span.lowerBound)])
            output.append(edit.bytes)
            position = edit.span.upperBound
        }
        output.append(data[(data.startIndex + position)..<(data.startIndex + tableOffset)])

        // An object's new offset: moved by the edits before it.
        func moved(_ offset: Int) -> Int {
            offset + edits.filter { $0.span.upperBound <= offset }.reduce(0) { $0 + $1.bytes.count - $1.span.count }
        }
        let newTable = output.count
        var table = "xref\n"
        for section in sections {
            table += "\(section.first) \(section.entries.count)\n"
            for entry in section.entries {
                let offset = entry.inUse ? moved(entry.offset) : entry.offset
                table += String(format: "%010d %05d ", offset, entry.generation) + (entry.inUse ? "n" : "f") + "\r\n"
            }
        }
        output.append(Data(table.utf8))
        // The trailer as it was, then where the table now is.
        guard let trailer = data.range(of: Data("startxref".utf8), options: .backwards,
                                       in: (data.startIndex + trailerOffset)..<data.endIndex) else { return nil }
        output.append(data[(data.startIndex + trailerOffset)..<trailer.lowerBound])
        output.append(Data("startxref\n\(newTable)\n%%EOF\n".utf8))
        return output
    }
}
