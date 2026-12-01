import SwiftUI

/// Flat, opaque chrome — no translucency or glass.
enum Theme {
    #if os(macOS)
    static let bar = Color(nsColor: .windowBackgroundColor)
    static let strip = Color(nsColor: .controlBackgroundColor)
    static let panel = Color(nsColor: .windowBackgroundColor)
    static let canvas = Color(nsColor: .underPageBackgroundColor)
    static let field = Color(nsColor: .textBackgroundColor)
    #else
    static let bar = Color(uiColor: .systemBackground)
    static let strip = Color(uiColor: .secondarySystemBackground)
    static let panel = Color(uiColor: .systemBackground)
    static let canvas = Color(uiColor: .systemGray5)
    static let field = Color(uiColor: .secondarySystemBackground)
    #endif

    static let separator = Color.primary.opacity(0.12)
    static let hover = Color.primary.opacity(0.07)
    static let pressed = Color.primary.opacity(0.14)
    static let selection = Color.accentColor.opacity(0.15)
}

/// A one-point line between panels.
struct Separator: View {
    var vertical = false

    var body: some View {
        Rectangle()
            .fill(Theme.separator)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// Small uppercase heading for panel sections.
struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
    }
}

/// Borderless icon/text button with hover and active states.
struct ChromeButtonStyle: ButtonStyle {
    var isActive = false
    var horizontalPadding: CGFloat = 7

    func makeBody(configuration: Configuration) -> some View {
        ChromeButtonBody(configuration: configuration, isActive: isActive, horizontalPadding: horizontalPadding)
    }

    private struct ChromeButtonBody: View {
        let configuration: Configuration
        let isActive: Bool
        let horizontalPadding: CGFloat
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 13))
                .foregroundStyle(isActive ? Color.accentColor : Color.primary)
                .opacity(isEnabled ? 1 : 0.35)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(fill))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }

        private var fill: Color {
            if configuration.isPressed { return Theme.pressed }
            if isActive { return Theme.selection }
            if hovering && isEnabled { return Theme.hover }
            return .clear
        }
    }
}

extension ButtonStyle where Self == ChromeButtonStyle {
    static var chrome: ChromeButtonStyle { ChromeButtonStyle() }
    static func chrome(active: Bool) -> ChromeButtonStyle { ChromeButtonStyle(isActive: active) }
}

/// A row of colour swatches.
struct ColorDots: View {
    let selection: MarkupColor?
    var size: CGFloat = 16
    let onSelect: (MarkupColor) -> Void

    var body: some View {
        HStack(spacing: size * 0.55) {
            ForEach(MarkupColor.allCases) { color in
                Button {
                    onSelect(color)
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: size, height: size)
                        .overlay(Circle().stroke(Color.primary.opacity(0.15), lineWidth: 0.5))
                        .padding(3)
                        .overlay {
                            Circle()
                                .stroke(Color.accentColor, lineWidth: 2)
                                .opacity(selection == color ? 1 : 0)
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(color.title)
                .accessibilityLabel(color.title)
            }
        }
    }
}
