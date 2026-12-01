import SwiftUI
import CoreImage

/// Drawn over the PDF: the outline of the selected annotation and the floating markup bar.
struct CanvasOverlay: View {
    @ObservedObject var overlay: OverlayState
    let editor: EditorState

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                ForEach(Array(overlay.selectionLines.enumerated()), id: \.offset) { _, line in
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.28))
                        .frame(width: line.width, height: line.height)
                        .position(x: line.midX, y: line.midY)
                }
                .allowsHitTesting(false)

                if let frame = overlay.annotationFrame {
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .frame(width: frame.width + 8, height: frame.height + 8)
                        .position(x: frame.midX, y: frame.midY)
                        .allowsHitTesting(false)
                }

                if let loupe = overlay.loupe {
                    LoupeLens(loupe: loupe)
                        .position(loupe.center)
                        .allowsHitTesting(false)
                }

                if let preview = overlay.linkPreview {
                    LinkPreviewCard(content: preview.content)
                        .fixedSize()
                        .position(previewPosition(for: preview, in: geometry.size))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                if let frame = overlay.textSelectionFrame {
                    SelectionBar(editor: editor)
                        .fixedSize()
                        .position(barPosition(for: frame, in: geometry.size))
                        .transition(.opacity)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        // Keep the lens and previews inside the page area, off the toolbars.
        .clipped()
    }

    /// Below the link, or above it if there's no room; kept inside the view.
    private func previewPosition(for preview: LinkPreviewState, in size: CGSize) -> CGPoint {
        let card = LinkPreviewCard.cardSize(for: preview.content)
        let anchor = preview.anchor, gap: CGFloat = 8, margin: CGFloat = 8
        var y = anchor.maxY + gap + card.height / 2
        if y + card.height / 2 > size.height - margin, anchor.minY - gap - card.height > margin {
            y = anchor.minY - gap - card.height / 2
        }
        let halfWidth = card.width / 2
        let x = min(max(anchor.midX, halfWidth + margin), max(size.width - halfWidth - margin, halfWidth + margin))
        return CGPoint(x: x, y: max(y, card.height / 2 + margin))
    }

    /// Above the selection, or below it if there's no room; kept inside the view.
    private func barPosition(for frame: CGRect, in size: CGSize) -> CGPoint {
        let halfWidth: CGFloat = 150, gap: CGFloat = 24
        let x = min(max(frame.midX, halfWidth), max(size.width - halfWidth, halfWidth))
        let y = frame.minY - gap > 20 ? frame.minY - gap : frame.maxY + gap
        return CGPoint(x: x, y: min(max(y, 20), size.height - 20))
    }
}

/// Quick markup for selected text: highlight colours, underline, strikethrough, copy.
private struct SelectionBar: View {
    let editor: EditorState

    var body: some View {
        HStack(spacing: 2) {
            ForEach([MarkupColor.yellow, .green, .blue, .pink], id: \.self) { color in
                Button {
                    editor.markupSelection(.highlight, color: color)
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Color.primary.opacity(0.15), lineWidth: 0.5))
                }
                .buttonStyle(.chrome)
                .help("Highlight \(color.title)")
            }

            Separator(vertical: true).frame(height: 16).padding(.horizontal, 3)

            Button { editor.markupSelection(.underline) } label: { Image(systemName: "underline") }
                .buttonStyle(.chrome)
                .help("Underline")
            Button { editor.markupSelection(.strikeOut) } label: { Image(systemName: "strikethrough") }
                .buttonStyle(.chrome)
                .help("Strikethrough")

            Separator(vertical: true).frame(height: 16).padding(.horizontal, 3)

            Button { editor.copySelection() } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.chrome)
                .help("Copy")
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bar))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.separator))
        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
    }
}

/// Hover card for a link: a crop of the target (equation, reference, page) or a web address.
private struct LinkPreviewCard: View {
    let content: LinkPreviewContent

    static let captionHeight: CGFloat = 22

    /// The card's size, used for positioning before layout.
    static func cardSize(for content: LinkPreviewContent) -> CGSize {
        if content.image == nil { return CGSize(width: min(420, CGFloat(content.caption.count) * 6.5 + 40), height: 30) }
        return CGSize(width: content.size.width + 2, height: content.size.height + captionHeight + 2)
    }

    var body: some View {
        Group {
            if let image = content.image {
                VStack(spacing: 0) {
                    Image(decorative: image, scale: content.renderScale)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: content.size.width, height: content.size.height)
                    Separator()
                    Text(content.caption)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .frame(height: Self.captionHeight - 1)
                        .background(Theme.bar)
                }
                .frame(width: content.size.width)
            } else {
                Label(content.caption, systemImage: "link")
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: 420, minHeight: 28)
                    .background(Theme.bar)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.separator))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}

/// The magnifying lens: a magnified view of the page centred on the pointer.
private struct LoupeLens: View {
    let loupe: LoupeState

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: loupe.cornerRadius, style: .continuous)
        Image(decorative: lensImage, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: loupe.size.width, height: loupe.size.height)
            .clipShape(shape)
            .overlay(shape.stroke(Color.primary.opacity(0.35), lineWidth: 1))
            .overlay(shape.stroke(Color.white.opacity(0.6), lineWidth: 3).padding(1))
            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
    }

    /// The page render, recoloured like the page view (sepia, dark, …).
    private var lensImage: CGImage {
        #if os(macOS)
        let filters = PageAppearanceFilters.filters(for: loupe.appearance)
        guard !filters.isEmpty else { return loupe.image }
        var image = CIImage(cgImage: loupe.image)
        for filter in filters {
            filter.setValue(image, forKey: kCIInputImageKey)
            image = filter.outputImage ?? image
        }
        return CIContext().createCGImage(image, from: CIImage(cgImage: loupe.image).extent) ?? loupe.image
        #else
        return loupe.image
        #endif
    }
}
