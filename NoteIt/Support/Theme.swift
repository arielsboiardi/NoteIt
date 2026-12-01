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

/// The preset colours as dots, then a colour well for any other colour.
/// `selection` is ringed: its dot, or the well when it isn't a preset.
struct ColorDots: View {
    let selection: PlatformColor?
    var size: CGFloat = 16
    let onSelect: (PlatformColor) -> Void

    private var selectedPreset: MarkupColor? { selection.flatMap(MarkupColor.nearest(to:)) }

    var body: some View {
        HStack(spacing: size * 0.55) {
            ForEach(MarkupColor.allCases) { color in
                Button {
                    onSelect(color.platformColor)
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: size, height: size)
                        .overlay(Circle().stroke(Color.primary.opacity(0.15), lineWidth: 0.5))
                        .padding(3)
                        .overlay {
                            Circle()
                                .stroke(Color.accentColor, lineWidth: 2)
                                .opacity(selectedPreset == color ? 1 : 0)
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(color.title)
                .accessibilityLabel(color.title)
            }
            CustomColorWell(selection: selection, isSelected: selection != nil && selectedPreset == nil,
                            size: size, onSelect: onSelect)
        }
    }
}

/// The system colour picker, for colours outside the presets.
///
/// The picker reports every step while you drag in it; the colour is applied once it
/// settles, so a change is one undo step rather than dozens.
private struct CustomColorWell: View {
    let selection: PlatformColor?
    let isSelected: Bool
    let size: CGFloat
    let onSelect: (PlatformColor) -> Void

    @State private var picked: Color?
    @State private var pending: DispatchWorkItem?

    var body: some View {
        ColorPicker("Other Colour", selection: Binding(
            get: { picked ?? selection.map { Color($0) } ?? .gray },
            set: { color in
                picked = color
                pending?.cancel()
                let work = DispatchWorkItem {
                    picked = nil
                    onSelect(Self.rgb(color))
                }
                pending = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
            }
        ), supportsOpacity: false)
        .labelsHidden()
        .frame(minHeight: size + 6)
        .padding(.horizontal, 2)
        .overlay {
            Capsule()
                .stroke(Color.accentColor, lineWidth: 2)
                .opacity(isSelected ? 1 : 0)
                .allowsHitTesting(false)
        }
        .help("Other colour…")
    }

    /// PDF annotations store RGB; picked colours can be in other colour spaces.
    private static func rgb(_ color: Color) -> PlatformColor {
        let platform = PlatformColor(color)
        #if os(macOS)
        return platform.usingColorSpace(.sRGB) ?? platform
        #else
        return platform
        #endif
    }
}
