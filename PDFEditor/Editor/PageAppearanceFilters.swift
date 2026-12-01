#if os(macOS)
import AppKit
import CoreImage

/// Core Image filters that recolour pages for each `PageAppearance`.
///
/// Each style maps black (text) to an ink colour and white (paper) to a paper colour,
/// channel by channel, so figures and highlights keep their colours roughly rather than
/// being flattened to two tones. Dark styles first invert brightness and turn hues back
/// half a turn, so yellow stays yellow.
enum PageAppearanceFilters {
    static func filters(for appearance: PageAppearance) -> [CIFilter] {
        switch appearance {
        case .normal:
            return []
        case .dark:
            return (invertKeepingHue() + [mapInverted(text: rgb(0.88, 0.88, 0.88), paper: rgb(0.11, 0.11, 0.12))])
                .compactMap { $0 }
        case .sepia:
            return [map(ink: rgb(0.30, 0.22, 0.14), paper: rgb(0.96, 0.91, 0.80))].compactMap { $0 }
        case .solarizedLight:
            // Solarized base3 paper; base02 for text (the palette's base00 is too faint for
            // the thin, small type of most PDFs).
            return [map(ink: rgb(0x07, 0x36, 0x42, scale: 255), paper: rgb(0xfd, 0xf6, 0xe3, scale: 255))]
                .compactMap { $0 }
        case .solarizedDark:
            // Solarized base03 paper; base2 for text (base0 is too faint for small PDF type).
            return (invertKeepingHue() + [mapInverted(text: rgb(0xee, 0xe8, 0xd5, scale: 255), paper: rgb(0x00, 0x2b, 0x36, scale: 255))])
                .compactMap { $0 }
        }
    }

    /// The background colour to give the PDF view so that, once filtered, the area
    /// around pages is a little different from the page itself.
    static func backgroundInput(for appearance: PageAppearance) -> NSColor {
        switch appearance {
        case .normal: .underPageBackgroundColor
        case .sepia, .solarizedLight: NSColor(white: 0.78, alpha: 1) // a darker paper tone
        case .dark, .solarizedDark: NSColor(white: 0.90, alpha: 1)    // a slightly lighter dark tone
        }
    }

    // MARK: - Building blocks

    private typealias RGB = (r: CGFloat, g: CGFloat, b: CGFloat)

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, scale: CGFloat = 1) -> RGB {
        (r / scale, g / scale, b / scale)
    }

    /// Black → `ink`, white → `paper`, linearly per channel.
    private static func map(ink: RGB, paper: RGB) -> CIFilter? {
        guard let filter = CIFilter(name: "CIColorMatrix") else { return nil }
        filter.setValue(CIVector(x: paper.r - ink.r, y: 0, z: 0, w: 0), forKey: "inputRVector")
        filter.setValue(CIVector(x: 0, y: paper.g - ink.g, z: 0, w: 0), forKey: "inputGVector")
        filter.setValue(CIVector(x: 0, y: 0, z: paper.b - ink.b, w: 0), forKey: "inputBVector")
        filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        filter.setValue(CIVector(x: ink.r, y: ink.g, z: ink.b, w: 0), forKey: "inputBiasVector")
        return filter
    }

    /// For use after `invertKeepingHue()`: the page is now black and text white, so
    /// black → `paper` and white → `text`.
    private static func mapInverted(text: RGB, paper: RGB) -> CIFilter? {
        map(ink: paper, paper: text)
    }

    private static func invertKeepingHue() -> [CIFilter?] {
        let hue = CIFilter(name: "CIHueAdjust")
        hue?.setValue(Double.pi, forKey: kCIInputAngleKey)
        return [CIFilter(name: "CIColorInvert"), hue]
    }
}
#endif
