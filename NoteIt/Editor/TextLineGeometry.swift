import PDFKit

/// Where the lines of a text selection are, for highlights, underlines and selection bands.
///
/// Positions come from PDFKit's line pieces (`selectionsByLine`), which are reliable even
/// in PDFs whose character-level data is off. Their *heights* are not: a single glyph from
/// an odd font (italics, symbols, decorative fonts) can swell a whole line's box several
/// times taller, and some fonts report empty boxes. So:
/// - a piece much taller than normal text is shrunk to a normal line height around its
///   own baseline (both taken as medians over its characters, so odd glyphs don't count);
/// - pieces with no height still count for the width of the line they sit on, so marks
///   don't stop a few letters short;
/// - pieces of the same line are joined, as in `AnnotationFactory.mergeLineRects`.
enum TextLineGeometry {
    static func lineRects(for selection: PDFSelection, on page: PDFPage) -> [CGRect] {
        let pieces = selection.selectionsByLine().filter { $0.pages.contains(page) }
        let em = typicalFontSize(of: selection, on: page)

        var sized: [CGRect] = []
        var flat: [CGRect] = []
        for piece in pieces {
            let box = piece.bounds(for: page)
            guard box.width > 0.5, !box.minX.isNaN, !box.minY.isNaN else { continue }
            if box.height <= 0.5 {
                flat.append(box)
            } else if let em, box.height > em * 1.6, let baseline = baseline(of: piece, on: page) {
                sized.append(normalLine(x: box.minX, width: box.width, baseline: baseline, em: em))
            } else {
                sized.append(box)
            }
        }

        var lines = AnnotationFactory.mergeLineRects(sized)

        // Pieces without height widen the line they sit on (or become one of their own).
        for piece in flat {
            if let index = lines.firstIndex(where: { piece.minY >= $0.minY - 2 && piece.minY <= $0.maxY + 2 }) {
                lines[index] = lines[index].union(CGRect(x: piece.minX, y: lines[index].minY,
                                                         width: piece.width, height: lines[index].height))
            } else if let em {
                lines.append(normalLine(x: piece.minX, width: piece.width, baseline: piece.minY, em: em))
            }
        }
        return lines
    }

    /// A line box from a little below the baseline (descenders) to above the capitals.
    private static func normalLine(x: CGFloat, width: CGFloat, baseline: CGFloat, em: CGFloat) -> CGRect {
        CGRect(x: x, y: baseline - 0.25 * em, width: width, height: 1.1 * em)
    }

    // MARK: - Estimates from character boxes

    /// The body text's font size, estimated from glyph heights: the taller letters
    /// (capitals, ascenders) are about 0.7 em. A few odd glyphs don't move the estimate.
    private static func typicalFontSize(of selection: PDFSelection, on page: PDFPage) -> CGFloat? {
        let heights = characterBoxes(of: selection, on: page).map(\.height).filter { $0 > 0.5 }.sorted()
        guard heights.count >= 3 else { return nil }
        let tall = heights[Int(Double(heights.count - 1) * 0.75)]
        return tall / 0.7
    }

    /// The median bottom of a piece's glyphs: most letters sit on the baseline.
    private static func baseline(of piece: PDFSelection, on page: PDFPage) -> CGFloat? {
        let bottoms = characterBoxes(of: piece, on: page).filter { $0.height > 0.5 }.map(\.minY).sorted()
        guard !bottoms.isEmpty else { return nil }
        return bottoms[bottoms.count / 2]
    }

    private static func characterBoxes(of selection: PDFSelection, on page: PDFPage) -> [CGRect] {
        guard let text = page.string as NSString? else { return [] }
        var boxes: [CGRect] = []
        for index in 0..<selection.numberOfTextRanges(on: page) {
            let range = selection.range(at: index, on: page)
            guard range.location != NSNotFound else { continue }
            for i in range.location..<min(range.location + range.length, text.length) {
                let code = text.character(at: i)
                if code == 10 || code == 13 || code == 32 || code == 9 { continue }
                let box = page.characterBounds(at: i)
                if box.size == .zero && box.origin == .zero { continue }
                if box.minX.isNaN || box.minY.isNaN { continue }
                boxes.append(box)
            }
        }
        return boxes
    }
}
