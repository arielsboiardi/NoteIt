import SwiftUI
#if os(macOS)
import AppKit
#endif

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

/// A dot-sized button for colours outside the presets: on the Mac it opens the system
/// Colours panel, on iOS the system colour picker.
///
/// Pickers report every step while you drag in them; the colour is applied once it
/// settles, so a change is one undo step rather than dozens.
private struct CustomColorWell: View {
    let selection: PlatformColor?
    let isSelected: Bool
    let size: CGFloat
    let onSelect: (PlatformColor) -> Void

    @State private var pending: DispatchWorkItem?
    #if os(macOS)
    @State private var panelTarget = ColorPanelTarget()
    #endif

    var body: some View {
        well
            .padding(3)
            .overlay {
                Circle()
                    .stroke(Color.accentColor, lineWidth: 2)
                    .opacity(isSelected ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .help("Other colour…")
            .accessibilityLabel("Other colour")
    }

    #if os(macOS)
    private var well: some View {
        Button {
            panelTarget.open(with: selection) { color in settle(color) }
        } label: {
            // The picked colour inside a rainbow ring; just the rainbow when a preset is chosen.
            Circle()
                .fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red],
                                      center: .center))
                .overlay {
                    if isSelected, let selection {
                        Circle().fill(Color(selection)).padding(size * 0.22)
                    }
                }
                .frame(width: size, height: size)
                .overlay(Circle().stroke(Color.primary.opacity(0.15), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onDisappear { panelTarget.detach() }
    }
    #else
    @State private var picked: Color?

    private var well: some View {
        ColorPicker("Other Colour", selection: Binding(
            get: { picked ?? selection.map { Color($0) } ?? .gray },
            set: { color in
                picked = color
                settle(PlatformColor(color))
            }
        ), supportsOpacity: false)
        .labelsHidden()
        .frame(width: size, height: size)
    }
    #endif

    private func settle(_ color: PlatformColor) {
        pending?.cancel()
        let work = DispatchWorkItem {
            #if os(iOS)
            picked = nil
            #endif
            onSelect(Self.rgb(color))
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// PDF annotations store RGB; picked colours can be in other colour spaces.
    private static func rgb(_ color: PlatformColor) -> PlatformColor {
        #if os(macOS)
        return color.usingColorSpace(.sRGB) ?? color
        #else
        return color
        #endif
    }
}

#if os(macOS)
/// Receives the shared Colours panel's changes for one colour well.
private final class ColorPanelTarget: NSObject {
    private var onChange: ((NSColor) -> Void)?
    /// The well the panel currently reports to (the panel has no getter for its target).
    private static weak var active: ColorPanelTarget?

    func open(with color: NSColor?, onChange: @escaping (NSColor) -> Void) {
        let panel = NSColorPanel.shared
        // Point the panel at this well before setting its colour, so the old
        // target isn't sent this colour.
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.showsAlpha = false
        if let color { panel.color = color }
        self.onChange = onChange
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        Self.active = self
        panel.orderFront(nil)
    }

    /// Stops following the panel (the well went away, e.g. the annotation was deselected).
    func detach() {
        onChange = nil
        let panel = NSColorPanel.shared
        if Self.active === self {
            panel.setTarget(nil)
            panel.setAction(nil)
            Self.active = nil
        }
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        onChange?(sender.color)
    }
}
#endif
