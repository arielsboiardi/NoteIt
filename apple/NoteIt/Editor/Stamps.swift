import PDFKit
import CoreText
import SwiftUI
import UniformTypeIdentifiers

// Stamps and signatures are PDF stamp annotations (/Stamp) carrying their own picture
// (an /AP appearance stream). The app draws that picture (`StampAnnotation`) and PDFKit
// saves the drawing into the file, so every PDF app shows the same thing: text as glyph
// outlines (no fonts to embed), signatures as strokes, images as images. Opened again,
// PDFKit draws the saved picture, scaled to the annotation's bounds.
//
// The Windows and Linux app writes the same: a /Stamp with NoteIt's key /NoteItStamp
// saying what it is (Signature, Text, Image or the name of a standard stamp).

/// The standard stamp names of the PDF specification, as Acrobat offers them.
enum StandardStamp: String, CaseIterable, Identifiable, Codable {
    case approved = "Approved", notApproved = "NotApproved", draft = "Draft", final = "Final"
    case confidential = "Confidential", forComment = "ForComment", forPublicRelease = "ForPublicRelease"
    case notForPublicRelease = "NotForPublicRelease", asIs = "AsIs", departmental = "Departmental"
    case experimental = "Experimental", expired = "Expired", sold = "Sold", topSecret = "TopSecret"

    var id: String { rawValue }

    /// The words on the stamp.
    var title: String {
        switch self {
        case .approved: "APPROVED"
        case .notApproved: "NOT APPROVED"
        case .draft: "DRAFT"
        case .final: "FINAL"
        case .confidential: "CONFIDENTIAL"
        case .forComment: "FOR COMMENT"
        case .forPublicRelease: "FOR PUBLIC RELEASE"
        case .notForPublicRelease: "NOT FOR PUBLIC RELEASE"
        case .asIs: "AS IS"
        case .departmental: "DEPARTMENTAL"
        case .experimental: "EXPERIMENTAL"
        case .expired: "EXPIRED"
        case .sold: "SOLD"
        case .topSecret: "TOP SECRET"
        }
    }

    /// Green for approval, red for warnings, blue otherwise.
    var color: StampColor {
        switch self {
        case .approved, .final, .forPublicRelease, .sold: .green
        case .notApproved, .confidential, .notForPublicRelease, .expired, .topSecret: .red
        default: .blue
        }
    }
}

/// The colours stamps and signatures come in.
enum StampColor: String, CaseIterable, Identifiable, Codable {
    case red, green, blue, black, navy

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var platformColor: PlatformColor {
        switch self {
        case .red: PlatformColor(red: 0.80, green: 0.12, blue: 0.12, alpha: 1)
        case .green: PlatformColor(red: 0.10, green: 0.55, blue: 0.22, alpha: 1)
        case .blue: PlatformColor(red: 0.12, green: 0.30, blue: 0.75, alpha: 1)
        case .black: PlatformColor(white: 0.08, alpha: 1)
        case .navy: PlatformColor(red: 0.07, green: 0.13, blue: 0.42, alpha: 1)
        }
    }
}

/// A saved signature: drawn strokes, or a name typed in a handwriting font.
struct Signature: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Drawn: strokes in a box `size` big, y down (as drawn on screen).
    var strokes: [[CGPoint]] = []
    var size = CGSize(width: 1, height: 1)
    /// Typed: the name and its font's PostScript name.
    var text: String?
    var fontName: String?
    var color: StampColor = .black

    /// Fonts offered for typed signatures, those installed.
    static let fonts = ["SnellRoundhand", "BradleyHandITCTT-Bold", "Zapfino", "Noteworthy-Light", "SavoyeLetPlain"]
        .filter { CTFontCopyPostScriptName(CTFontCreateWithName($0 as CFString, 12, nil)) as String == $0 }
}

/// A text stamp of the user's: their words, optionally with the date and time it's placed.
struct TextStamp: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var color: StampColor = .red
    var dated = false
}

/// An image stamp of the user's: a picture file kept in the library.
struct ImageStamp: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var fileName: String
}

/// What a stamp annotation shows.
enum StampContent: Equatable {
    case standard(StandardStamp)
    /// Text lines (the second, if any, smaller: the date).
    case text(String, date: String?, color: StampColor)
    case image(CGImage)
    case signature(Signature)

    /// NoteIt's /NoteItStamp value.
    var kind: String {
        switch self {
        case .standard(let stamp): stamp.rawValue
        case .text: "Text"
        case .image: "Image"
        case .signature: "Signature"
        }
    }

    /// Width over height, which the stamp keeps.
    var aspectRatio: CGFloat {
        let size = StampDrawing.naturalSize(of: self)
        return size.width / max(size.height, 1)
    }

    /// The size a click places it at, in points.
    var defaultSize: CGSize {
        switch self {
        case .image:
            let ratio = aspectRatio
            return ratio >= 1 ? CGSize(width: 150, height: 150 / ratio) : CGSize(width: 150 * ratio, height: 150)
        default:
            return StampDrawing.naturalSize(of: self)
        }
    }

    static func == (lhs: StampContent, rhs: StampContent) -> Bool {
        switch (lhs, rhs) {
        case let (.standard(a), .standard(b)): a == b
        case let (.text(a, d1, c1), .text(b, d2, c2)): a == b && d1 == d2 && c1 == c2
        case let (.image(a), .image(b)): a === b
        case let (.signature(a), .signature(b)): a == b
        default: false
        }
    }
}

/// Draws stamps and signatures (page space, y up).
enum StampDrawing {
    static let stampTextSize: CGFloat = 20
    private static let stampFontName = "Helvetica-Bold"

    /// The size a stamp or signature is drawn at by default.
    static func naturalSize(of content: StampContent) -> CGSize {
        switch content {
        case .standard(let stamp):
            return boxSize(lines: [stamp.title], date: nil)
        case let .text(text, date, _):
            return boxSize(lines: [text], date: date)
        case .image(let image):
            return CGSize(width: image.width, height: image.height)
        case .signature(let signature):
            let size = signatureBounds(signature).size
            let scale = 40 / max(size.height, 1) // signatures start 40 pt tall
            return CGSize(width: max(size.width * scale, 20), height: 40)
        }
    }

    private static func boxSize(lines: [String], date: String?) -> CGSize {
        let font = CTFontCreateWithName(stampFontName as CFString, stampTextSize, nil)
        let small = CTFontCreateWithName(stampFontName as CFString, stampTextSize * 0.5, nil)
        var width = lines.map { lineWidth($0, font: font) }.max() ?? 0
        var height = stampTextSize * 1.15
        if let date {
            width = max(width, lineWidth(date, font: small))
            height += stampTextSize * 0.6
        }
        return CGSize(width: width + stampTextSize * 1.2, height: height + stampTextSize * 0.6)
    }

    private static func lineWidth(_ text: String, font: CTFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    static func draw(_ content: StampContent, in rect: CGRect, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        switch content {
        case .standard(let stamp):
            drawBox(lines: [stamp.title], date: nil, color: stamp.color.platformColor, in: rect, context: context)
        case let .text(text, date, color):
            drawBox(lines: [text], date: date, color: color.platformColor, in: rect, context: context)
        case .image(let image):
            context.interpolationQuality = .high
            context.draw(image, in: rect)
        case .signature(let signature):
            drawSignature(signature, in: rect, context: context)
        }
    }

    /// A rounded frame round centred text, scaled to fill `rect`.
    private static func drawBox(lines: [String], date: String?, color: PlatformColor, in rect: CGRect, context: CGContext) {
        let natural = boxSize(lines: lines, date: date)
        let scale = min(rect.width / natural.width, rect.height / natural.height)
        context.translateBy(x: rect.midX - natural.width * scale / 2, y: rect.midY - natural.height * scale / 2)
        context.scaleBy(x: scale, y: scale)
        let unit = stampTextSize
        let frame = CGRect(origin: .zero, size: natural).insetBy(dx: unit * 0.12, dy: unit * 0.12)
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        context.setLineWidth(unit * 0.15)
        context.addPath(CGPath(roundedRect: frame, cornerWidth: unit * 0.35, cornerHeight: unit * 0.35, transform: nil))
        context.strokePath()

        let font = CTFontCreateWithName(stampFontName as CFString, unit, nil)
        let small = CTFontCreateWithName(stampFontName as CFString, unit * 0.5, nil)
        var baseline = natural.height - unit * 0.3 - unit * 0.95
        for line in lines {
            fillText(line, font: font, centredAt: natural.width / 2, baseline: baseline, context: context)
            baseline -= unit * 1.15
        }
        if let date {
            fillText(date, font: small, centredAt: natural.width / 2, baseline: unit * 0.55, context: context)
        }
    }

    /// Text as filled glyph outlines.
    static func fillText(_ text: String, font: CTFont, centredAt x: CGFloat, baseline: CGFloat, context: CGContext) {
        let path = textPath(text, font: font)
        let width = path.boundingBoxOfPath.isNull ? 0 : lineWidth(text, font: font)
        context.saveGState()
        context.translateBy(x: x - width / 2, y: baseline)
        context.addPath(path)
        context.fillPath()
        context.restoreGState()
    }

    /// The glyph outlines of one line of text, its baseline at y = 0, starting at x = 0.
    static func textPath(_ text: String, font: CTFont) -> CGPath {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                if let outline = CTFontCreatePathForGlyph(runFont, glyph, nil) {
                    path.addPath(outline, transform: CGAffineTransform(translationX: position.x, y: position.y))
                }
            }
        }
        return path
    }

    /// A signature's shape in its own space (y up), and the stroke width drawn strokes get.
    static func signaturePath(_ signature: Signature) -> (path: CGPath, strokeWidth: CGFloat?) {
        if let text = signature.text, !text.isEmpty {
            let font = CTFontCreateWithName((signature.fontName ?? "SnellRoundhand") as CFString, 48, nil)
            return (textPath(text, font: font), nil)
        }
        let path = CGMutablePath()
        let height = signature.size.height
        for stroke in signature.strokes {
            let points = stroke.map { CGPoint(x: $0.x, y: height - $0.y) }
            guard let first = points.first else { continue }
            path.move(to: first)
            if points.count == 1 {
                path.addLine(to: CGPoint(x: first.x + 0.1, y: first.y))
                continue
            }
            // Smoothed through the midpoints between samples.
            for i in 1..<points.count {
                let mid = CGPoint(x: (points[i - 1].x + points[i].x) / 2, y: (points[i - 1].y + points[i].y) / 2)
                path.addQuadCurve(to: mid, control: points[i - 1])
            }
            path.addLine(to: points[points.count - 1])
        }
        return (path, max(signature.size.height / 60, 1))
    }

    /// The part of a signature's space it covers, its strokes' width included.
    static func signatureBounds(_ signature: Signature) -> CGRect {
        let (path, width) = signaturePath(signature)
        let box = path.boundingBoxOfPath
        guard !box.isNull, box.width > 0 || box.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let pad = (width ?? 0) / 2 + 1
        return box.insetBy(dx: -pad, dy: -pad)
    }

    private static func drawSignature(_ signature: Signature, in rect: CGRect, context: CGContext) {
        let (path, width) = signaturePath(signature)
        let box = signatureBounds(signature)
        let scale = min(rect.width / box.width, rect.height / box.height)
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.midX, y: -box.midY)
        context.addPath(path)
        let color = signature.color.platformColor.cgColor
        if let width {
            context.setStrokeColor(color)
            context.setLineWidth(width)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
        } else {
            context.setFillColor(color)
            context.fillPath()
        }
    }

    /// A small picture of a stamp or signature, for menus.
    static func image(of content: StampContent, height: CGFloat) -> PlatformImage {
        let natural = content.defaultSize
        let size = CGSize(width: max(min(natural.width * height / max(natural.height, 1), height * 6), 1), height: height)
        #if os(macOS)
        return NSImage(size: size, flipped: false) { rect in
            if let context = NSGraphicsContext.current?.cgContext { draw(content, in: rect, context: context) }
            return true
        }
        #else
        return UIGraphicsImageRenderer(size: size).image { renderer in
            let context = renderer.cgContext
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            draw(content, in: CGRect(origin: .zero, size: size), context: context)
        }
        #endif
    }
}

/// A stamp or signature placed in this session: drawn by the app, and PDFKit saves the
/// drawing as its appearance. (Read back from a file, a stamp is PDFKit's own and is
/// drawn from that saved appearance.)
final class StampAnnotation: PDFAnnotation {
    let content: StampContent

    init(content: StampContent, bounds: CGRect) {
        self.content = content
        super.init(bounds: bounds, forType: .stamp, withProperties: nil)
        if case .standard(let stamp) = content { stampName = stamp.rawValue }
        setValue("/" + content.kind, forAnnotationKey: .noteItStamp)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard shouldDisplay else { return }
        StampDrawing.draw(content, in: bounds, context: context)
    }
}

extension PDFAnnotationKey {
    /// What a stamp is: Signature, Text, Image, or a standard stamp's name.
    static let noteItStamp = PDFAnnotationKey(rawValue: "/NoteItStamp")
}

extension PDFAnnotation {
    var isStamp: Bool { subtypeName == "Stamp" }

    /// A signature placed with NoteIt.
    var isSignature: Bool { isStamp && stampKind == "Signature" }

    /// NoteIt's note of what a stamp is, if it has one.
    var stampKind: String? {
        guard let raw = value(forAnnotationKey: .noteItStamp) as? String else { return nil }
        return raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
    }

    /// Width over height, which resizing keeps.
    var stampAspectRatio: CGFloat { bounds.width / max(bounds.height, 1) }
}

/// The user's signatures and stamps, kept in the app's Application Support folder (not
/// in preferences): Signatures.json, Stamps.json and the image stamps' files.
@MainActor
final class StampLibrary: ObservableObject {
    static let shared = StampLibrary()

    @Published private(set) var signatures: [Signature] = []
    @Published private(set) var textStamps: [TextStamp] = []
    @Published private(set) var imageStamps: [ImageStamp] = []

    private let folder: URL

    private struct StampFile: Codable {
        var text: [TextStamp] = []
        var images: [ImageStamp] = []
    }

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NoteIt", isDirectory: true)
        self.folder = base
        try? FileManager.default.createDirectory(at: base.appendingPathComponent("Stamps"), withIntermediateDirectories: true)
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: base.appendingPathComponent("Signatures.json")),
           let saved = try? decoder.decode([Signature].self, from: data) {
            signatures = saved
        }
        if let data = try? Data(contentsOf: base.appendingPathComponent("Stamps.json")),
           let saved = try? decoder.decode(StampFile.self, from: data) {
            textStamps = saved.text
            imageStamps = saved.images
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        try? encoder.encode(signatures).write(to: folder.appendingPathComponent("Signatures.json"), options: .atomic)
        try? encoder.encode(StampFile(text: textStamps, images: imageStamps))
            .write(to: folder.appendingPathComponent("Stamps.json"), options: .atomic)
    }

    func add(_ signature: Signature) { signatures.append(signature); save() }
    func remove(_ signature: Signature) { signatures.removeAll { $0.id == signature.id }; save() }

    func add(_ stamp: TextStamp) { textStamps.append(stamp); save() }
    func remove(_ stamp: TextStamp) { textStamps.removeAll { $0.id == stamp.id }; save() }

    /// Keeps a copy of a picture as an image stamp. Returns nil if it isn't an image.
    @discardableResult
    func addImage(from url: URL) -> ImageStamp? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), Self.cgImage(from: data) != nil else { return nil }
        let stamp = ImageStamp(name: url.deletingPathExtension().lastPathComponent,
                               fileName: UUID().uuidString + "." + (url.pathExtension.isEmpty ? "png" : url.pathExtension))
        guard (try? data.write(to: folder.appendingPathComponent("Stamps").appendingPathComponent(stamp.fileName))) != nil
        else { return nil }
        imageStamps.append(stamp)
        save()
        return stamp
    }

    func remove(_ stamp: ImageStamp) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("Stamps").appendingPathComponent(stamp.fileName))
        imageStamps.removeAll { $0.id == stamp.id }
        save()
    }

    func image(of stamp: ImageStamp) -> CGImage? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("Stamps").appendingPathComponent(stamp.fileName))
        else { return nil }
        return Self.cgImage(from: data)
    }

    static func cgImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Turned upright, as photos are shown.
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2048]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).flatMap(eightBit)
    }

    /// The image redrawn with 8 bits per component in sRGB. PDFKit saves a 16-bit image
    /// declared as 16-bit but with 8-bit data, which other apps then show garbled.
    private static func eightBit(_ image: CGImage) -> CGImage? {
        let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)
        else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage() ?? image
    }
}

/// The stamp the Stamp tool places.
enum StampChoice: Equatable {
    case standard(StandardStamp)
    case text(TextStamp)
    case image(ImageStamp)
}

extension EditorState {
    /// What the Signature or Stamp tool would place now, if anything is picked.
    @MainActor
    func pendingStampContent(for tool: AnnotationTool) -> StampContent? {
        switch tool {
        case .signature:
            guard let signature = activeSignature ?? StampLibrary.shared.signatures.first else { return nil }
            return .signature(signature)
        case .stamp:
            switch activeStamp {
            case .standard(let stamp): return .standard(stamp)
            case .text(let stamp):
                let date = stamp.dated ? Date().formatted(date: .abbreviated, time: .shortened) : nil
                return .text(stamp.text, date: date, color: stamp.color)
            case .image(let stamp): return StampLibrary.shared.image(of: stamp).map { .image($0) }
            case nil: return nil
            }
        default:
            return nil
        }
    }

    /// Places a stamp or signature: in `rect` (page space; it keeps its proportions,
    /// centred there), or at its own size centred on `point`. Selected afterwards.
    @discardableResult
    func placeStamp(_ content: StampContent, at point: CGPoint, in rect: CGRect? = nil, on page: PDFPage) -> PDFAnnotation {
        let ratio = content.aspectRatio
        var size: CGSize
        if let rect, rect.width > 0, rect.height > 0 {
            size = rect.width / rect.height > ratio
                ? CGSize(width: rect.height * ratio, height: rect.height)
                : CGSize(width: rect.width, height: rect.width / ratio)
        } else {
            size = content.defaultSize
        }
        let pageBox = page.bounds(for: .cropBox)
        // No bigger than the page.
        let fit = min(1, pageBox.width / size.width, pageBox.height / size.height)
        size = CGSize(width: size.width * fit, height: size.height * fit)
        let centre = rect.map { CGPoint(x: $0.midX, y: $0.midY) } ?? point
        var frame = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
        frame.origin.x = min(max(frame.minX, pageBox.minX), pageBox.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, pageBox.minY), pageBox.maxY - frame.height)
        let stamp = StampAnnotation(content: content, bounds: frame)
        stamp.modificationDate = Date()
        if case .signature = content {
            add([(page, stamp)], actionName: "Add Signature")
        } else {
            add([(page, stamp)], actionName: "Add Stamp")
        }
        selectedAnnotation = stamp
        return stamp
    }

    /// Signs a signature field with a saved signature: placed over the field, filling it.
    @MainActor
    func sign(_ field: PDFAnnotation, with signature: Signature) {
        guard let page = field.page else { return }
        let rect = field.bounds.insetBy(dx: field.bounds.width * 0.04, dy: field.bounds.height * 0.08)
        placeStamp(.signature(signature), at: CGPoint(x: rect.midX, y: rect.midY), in: rect, on: page)
    }
}
