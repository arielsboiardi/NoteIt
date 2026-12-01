import SwiftUI
import PDFKit

#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
typealias PlatformImage = NSImage
typealias PlatformBezierPath = NSBezierPath

extension Image {
    init(platformImage: PlatformImage) { self.init(nsImage: platformImage) }
}

extension PlatformBezierPath {
    func addLine(to point: CGPoint) { line(to: point) }
}

extension NSValue {
    convenience init(pdfPoint: CGPoint) { self.init(point: pdfPoint) }
    var pdfPoint: CGPoint { pointValue }
}

func copyToPasteboard(_ string: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(string, forType: .string)
}
#else
import UIKit
typealias PlatformColor = UIColor
typealias PlatformImage = UIImage
typealias PlatformBezierPath = UIBezierPath

extension Image {
    init(platformImage: PlatformImage) { self.init(uiImage: platformImage) }
}

extension NSValue {
    convenience init(pdfPoint: CGPoint) { self.init(cgPoint: pdfPoint) }
    var pdfPoint: CGPoint { cgPointValue }
}

func copyToPasteboard(_ string: String) {
    UIPasteboard.general.string = string
}
#endif

extension PlatformColor {
    var alphaValue: CGFloat { cgColor.alpha }

    /// Compares RGB only (ignores opacity).
    func isApproximately(_ other: PlatformColor) -> Bool {
        func rgb(_ c: PlatformColor) -> (CGFloat, CGFloat, CGFloat)? {
            guard let converted = c.cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                      intent: .defaultIntent, options: nil),
                  let comps = converted.components, comps.count >= 3 else { return nil }
            return (comps[0], comps[1], comps[2])
        }
        guard let a = rgb(self), let b = rgb(other) else { return false }
        return abs(a.0 - b.0) < 0.05 && abs(a.1 - b.1) < 0.05 && abs(a.2 - b.2) < 0.05
    }
}

extension PDFAnnotation {
    /// The subtype without the leading slash, e.g. "Highlight", "Ink".
    var subtypeName: String {
        let raw = type ?? ""
        return raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
    }

    /// Annotation kinds the user creates and manages (as opposed to links and form fields).
    static let userEditableSubtypes: Set<String> = [
        "Highlight", "Underline", "StrikeOut", "Squiggly",
        "Text", "FreeText", "Ink", "Square", "Circle", "Line",
    ]

    var isUserAnnotation: Bool { Self.userEditableSubtypes.contains(subtypeName) }

    var isTextMarkup: Bool { ["Highlight", "Underline", "StrikeOut", "Squiggly"].contains(subtypeName) }

    /// For text markup: one rect per marked line, in page coordinates.
    /// Falls back to the whole bounds when there are no quad points.
    var lineRects: [CGRect] {
        let points = (quadrilateralPoints ?? []).map(\.pdfPoint)
        guard isTextMarkup, points.count >= 4 else { return [bounds] }
        return stride(from: 0, to: points.count - 3, by: 4).map { i in
            let quad = points[i..<i + 4]
            let xs = quad.map(\.x), ys = quad.map(\.y)
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
                .offsetBy(dx: bounds.minX, dy: bounds.minY)
        }
    }

    /// Whether a page-space point is on the annotation (on a marked line, for text markup).
    func hitTest(_ point: CGPoint, tolerance: CGFloat = 3) -> Bool {
        lineRects.contains { $0.insetBy(dx: -tolerance, dy: -tolerance).contains(point) }
    }

    /// Free-standing annotations can be dragged; text markup stays on its text.
    var isMovable: Bool { isUserAnnotation && !isTextMarkup }

    /// Off until opacity can be saved (PDFKit drops the /CA key). See `AnnotationTool.usesOpacity`.
    var supportsOpacity: Bool { false }
    var supportsWidth: Bool { ["Ink", "Square", "Circle", "Line"].contains(subtypeName) }

    var lineWidth: CGFloat { border?.lineWidth ?? 1 }

    func setLineWidth(_ width: CGFloat) {
        let newBorder = PDFBorder()
        newBorder.lineWidth = width
        border = newBorder
        paths?.forEach { $0.lineWidth = width }
    }

    var displayName: String {
        switch subtypeName {
        case "Highlight": "Highlight"
        case "Underline": "Underline"
        case "StrikeOut": "Strikethrough"
        case "Squiggly": "Squiggly"
        case "Text": "Note"
        case "FreeText": "Text Box"
        case "Ink": "Drawing"
        case "Square": "Rectangle"
        case "Circle": "Oval"
        case "Line": "Line"
        default: subtypeName
        }
    }

    var systemImage: String {
        switch subtypeName {
        case "Highlight": "highlighter"
        case "Underline": "underline"
        case "StrikeOut": "strikethrough"
        case "Text": "note.text"
        case "FreeText": "textformat"
        case "Ink": "scribble"
        default: "pencil"
        }
    }
}
