import XCTest
import CoreGraphics

/// Comparing PDF files: byte for byte but the file's /ID (which PDFKit makes anew on every
/// save), and object by object, for files that hold the same but are laid out differently
/// (PDFKit numbers objects and orders keys its own way each time it writes a file).
enum PDFComparison {
    /// Two files the same byte for byte, but for their /ID.
    static func assertSameBytes(_ data: Data, _ other: Data, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(data.count, other.count, "\(what): sizes differ", file: file, line: line)
        XCTAssertTrue(withoutFileID(data) == withoutFileID(other), "\(what): the bytes differ (see TestData/Output)",
                      file: file, line: line)
    }

    /// Two files with the same objects (see `difference(_:_:)`).
    static func assertSameContent(_ data: Data, _ other: Data, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(difference(data, other), "\(what) differ (see TestData/Output)", file: file, line: line)
    }

    /// Where two files' objects first differ, as a path of keys and indices from the
    /// catalog or the document info; nil if they don't. Every value reached from the
    /// catalog is compared: dictionaries by key, whatever their order; streams by their
    /// (decoded) data; indirect objects by what they hold, not their numbers. The trailer's
    /// /ID isn't among them.
    static func difference(_ data: Data, _ other: Data) -> String? {
        guard let a = CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init),
              let b = CGDataProvider(data: other as CFData).flatMap(CGPDFDocument.init),
              let catalogA = a.catalog, let catalogB = b.catalog else { return "not PDF" }
        var seen = Set<String>()
        if let found = difference(catalogA, catalogB, at: "catalog", seen: &seen) { return found }
        switch (a.info, b.info) {
        case let (infoA?, infoB?): return difference(infoA, infoB, at: "info", seen: &seen)
        case (nil, nil): return nil
        default: return "info: only in one"
        }
    }

    /// Where two dictionaries first differ, as a path of keys and indices; nil if nowhere.
    private static func difference(_ a: CGPDFDictionaryRef, _ b: CGPDFDictionaryRef, at path: String,
                                   seen: inout Set<String>) -> String? {
        // Objects referring back (a page's /Parent) are compared once.
        guard seen.insert("\(a)|\(b)").inserted else { return nil }
        let entriesA = entries(a), entriesB = entries(b)
        guard entriesA.keys.sorted() == entriesB.keys.sorted() else {
            return "\(path): keys \(entriesA.keys.sorted()) and \(entriesB.keys.sorted())"
        }
        for key in entriesA.keys.sorted() {
            if let found = difference(entriesA[key]!, entriesB[key]!, at: "\(path)/\(key)", seen: &seen) { return found }
        }
        return nil
    }

    private static func difference(_ a: CGPDFObjectRef, _ b: CGPDFObjectRef, at path: String,
                                   seen: inout Set<String>) -> String? {
        let type = CGPDFObjectGetType(a)
        guard type == CGPDFObjectGetType(b) else { return "\(path): types differ" }
        switch type {
        case .boolean:
            var x: CGPDFBoolean = 0, y: CGPDFBoolean = 0
            CGPDFObjectGetValue(a, .boolean, &x); CGPDFObjectGetValue(b, .boolean, &y)
            return x == y ? nil : "\(path): \(x) and \(y)"
        case .integer:
            var x: CGPDFInteger = 0, y: CGPDFInteger = 0
            CGPDFObjectGetValue(a, .integer, &x); CGPDFObjectGetValue(b, .integer, &y)
            return x == y ? nil : "\(path): \(x) and \(y)"
        case .real:
            var x: CGPDFReal = 0, y: CGPDFReal = 0
            CGPDFObjectGetValue(a, .real, &x); CGPDFObjectGetValue(b, .real, &y)
            return x == y ? nil : "\(path): \(x) and \(y)"
        case .name:
            var x: UnsafePointer<CChar>?, y: UnsafePointer<CChar>?
            CGPDFObjectGetValue(a, .name, &x); CGPDFObjectGetValue(b, .name, &y)
            let nx = x.map { String(cString: $0) }, ny = y.map { String(cString: $0) }
            return nx == ny ? nil : "\(path): /\(nx ?? "") and /\(ny ?? "")"
        case .string:
            var x: CGPDFStringRef?, y: CGPDFStringRef?
            CGPDFObjectGetValue(a, .string, &x); CGPDFObjectGetValue(b, .string, &y)
            return bytes(x) == bytes(y) ? nil : "\(path): strings differ"
        case .array:
            var x: CGPDFArrayRef?, y: CGPDFArrayRef?
            CGPDFObjectGetValue(a, .array, &x); CGPDFObjectGetValue(b, .array, &y)
            guard let x, let y else { return nil }
            guard CGPDFArrayGetCount(x) == CGPDFArrayGetCount(y) else { return "\(path): lengths differ" }
            for i in 0..<CGPDFArrayGetCount(x) {
                var ex: CGPDFObjectRef?, ey: CGPDFObjectRef?
                guard CGPDFArrayGetObject(x, i, &ex), CGPDFArrayGetObject(y, i, &ey), let ex, let ey else {
                    return "\(path)[\(i)]: unreadable"
                }
                if let found = difference(ex, ey, at: "\(path)[\(i)]", seen: &seen) { return found }
            }
            return nil
        case .dictionary:
            var x: CGPDFDictionaryRef?, y: CGPDFDictionaryRef?
            CGPDFObjectGetValue(a, .dictionary, &x); CGPDFObjectGetValue(b, .dictionary, &y)
            guard let x, let y else { return nil }
            return difference(x, y, at: path, seen: &seen)
        case .stream:
            var x: CGPDFStreamRef?, y: CGPDFStreamRef?
            CGPDFObjectGetValue(a, .stream, &x); CGPDFObjectGetValue(b, .stream, &y)
            guard let x, let y else { return nil }
            var formatX = CGPDFDataFormat.raw, formatY = CGPDFDataFormat.raw
            let dataX = CGPDFStreamCopyData(x, &formatX) as Data?, dataY = CGPDFStreamCopyData(y, &formatY) as Data?
            guard dataX == dataY else { return "\(path): stream data differs" }
            guard let dx = CGPDFStreamGetDictionary(x), let dy = CGPDFStreamGetDictionary(y) else { return nil }
            return difference(dx, dy, at: path, seen: &seen)
        default:
            return nil
        }
    }

    private static func entries(_ dictionary: CGPDFDictionaryRef) -> [String: CGPDFObjectRef] {
        var result: [String: CGPDFObjectRef] = [:]
        CGPDFDictionaryApplyBlock(dictionary, { key, value, _ in
            result[String(cString: key)] = value
            return true
        }, nil)
        return result
    }

    private static func bytes(_ string: CGPDFStringRef?) -> Data? {
        guard let string, let pointer = CGPDFStringGetBytePtr(string) else { return nil }
        return Data(bytes: pointer, count: CGPDFStringGetLength(string))
    }

    /// `data` with every /ID array emptied (PDFKit writes one, in the trailer).
    static func withoutFileID(_ data: Data) -> Data {
        let text = String(data: data, encoding: .isoLatin1) ?? ""
        let blank = text.replacingOccurrences(of: #"/ID\s*\[\s*<[0-9A-Fa-f]*>\s*<[0-9A-Fa-f]*>\s*\]"#, with: "/ID []",
                                              options: .regularExpression)
        return blank.data(using: .isoLatin1) ?? Data()
    }
}
