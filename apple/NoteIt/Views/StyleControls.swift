import PDFKit
import SwiftUI

/// A line's thickness (presets or any value), dashes and opacity: for a drawing, a Line or
/// an area's outline, in the toolbar and in a selected annotation's bar. Shows the values
/// given and reports choices (a slider when it's let go, so a drag is one change).
struct LineStyleControls: View {
    var width: CGFloat
    var dash: LineDash
    var opacity: Double
    var onWidth: (CGFloat) -> Void
    var onDash: (LineDash) -> Void
    var onOpacity: (Double) -> Void

    static let widthPresets: [CGFloat] = [1, 2, 4, 8]
    static let widthRange: ClosedRange<CGFloat> = 0.25...50

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Thickness")
            HStack(spacing: 4) {
                ForEach(Self.widthPresets, id: \.self) { preset in
                    Button { onWidth(preset) } label: {
                        Circle().fill(Color.primary)
                            .frame(width: 3 + preset, height: 3 + preset)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.chrome(active: abs(width - preset) < 0.01))
                    .help("\(Int(preset)) pt")
                }
                WidthField(width: width, onCommit: onWidth)
                    .padding(.leading, 4)
            }

            SectionLabel("Style")
            HStack(spacing: 4) {
                ForEach(LineDash.allCases) { style in
                    Button { onDash(style) } label: {
                        Path { path in
                            path.move(to: CGPoint(x: 3, y: 10))
                            path.addLine(to: CGPoint(x: 31, y: 10))
                        }
                        .stroke(Color.primary, style: StrokeStyle(lineWidth: 2, dash: style.pattern(width: 2) ?? []))
                        .frame(width: 34, height: 20)
                    }
                    .buttonStyle(.chrome(active: dash == style))
                    .help(style.title)
                }
            }

            SectionLabel("Opacity")
            PercentSlider(value: opacity, onCommit: onOpacity)
        }
    }
}

/// A button for a line's style; its popover holds LineStyleControls.
struct LineStyleButton: View {
    var width: CGFloat
    var dash: LineDash
    var opacity: Double
    var onWidth: (CGFloat) -> Void
    var onDash: (LineDash) -> Void
    var onOpacity: (Double) -> Void
    @State private var shows = false

    var body: some View {
        Button { shows.toggle() } label: { Image(systemName: "lineweight").frame(width: 20) }
            .buttonStyle(.chrome(active: shows))
            .help("Line style")
            .dropDown(isPresented: $shows) {
                LineStyleControls(width: width, dash: dash, opacity: opacity,
                                  onWidth: onWidth, onDash: onDash, onOpacity: onOpacity)
                    .padding(14)
            }
    }
}

/// An area's outline and fill: two icons that turn them on and off (an area keeps one of
/// them, so the last one on stays on), then the settings of those that are on: the
/// outline's line style, the fill's opacity. In the Area tool's menu and in a selected
/// area's bar.
struct AreaParts: View {
    var outlined: Bool
    var filled: Bool
    var width: CGFloat
    var dash: LineDash
    var opacity: Double
    var fillOpacity: Double
    /// The fill's own colour; nil: the outline's.
    var fillColor: PlatformColor?
    var outlineColor: PlatformColor
    var onOutline: (Bool) -> Void
    var onFill: (Bool) -> Void
    var onWidth: (CGFloat) -> Void
    var onDash: (LineDash) -> Void
    var onOpacity: (Double) -> Void
    var onFillOpacity: (Double) -> Void
    var onFillColor: (PlatformColor?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                Button { if !outlined || filled { onOutline(!outlined) } } label: {
                    Image(systemName: "rectangle.dashed").frame(width: 20)
                }
                .buttonStyle(.chrome(active: outlined))
                .help(outlined ? "Outline: on" : "Outline: off")
                Button { if !filled || outlined { onFill(!filled) } } label: {
                    Image(systemName: "rectangle.fill").frame(width: 20)
                }
                .buttonStyle(.chrome(active: filled))
                .help(filled ? "Fill: on" : "Fill: off")
            }
            if outlined {
                Text("Outline").font(.system(size: 12, weight: .semibold))
                LineStyleControls(width: width, dash: dash, opacity: opacity,
                                  onWidth: onWidth, onDash: onDash, onOpacity: onOpacity)
            }
            if filled {
                Text("Fill").font(.system(size: 12, weight: .semibold))
                // Its own colour only beside an outline; alone, the main colour is its colour.
                if outlined {
                    SectionLabel("Colour")
                    HStack(spacing: 6) {
                        Button { onFillColor(nil) } label: { Image(systemName: "link").frame(width: 20) }
                            .buttonStyle(.chrome(active: fillColor == nil))
                            .help("Same as the outline")
                        ColorDots(selection: fillColor ?? outlineColor, size: 15) { picked in
                            let opaque = picked.withAlphaComponent(1)
                            onFillColor(PDFAnnotation.sameColor(opaque, outlineColor) ? nil : opaque)
                        }
                    }
                }
                SectionLabel("Opacity")
                PercentSlider(value: fillOpacity, onCommit: onFillOpacity)
            }
        }
    }
}

/// Any line width, typed in points.
private struct WidthField: View {
    let width: CGFloat
    let onCommit: (CGFloat) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 2) {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 12).monospacedDigit())
                .frame(width: 30)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            Text("pt").font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.field))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(focused ? Color.accentColor : Theme.separator))
        .help("Any thickness from 0.25 to 50 pt")
        .onAppear { text = Self.format(width) }
        .onChange(of: width) { _, new in text = Self.format(new) }
    }

    private func commit() {
        let typed = Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
        if let typed, LineStyleControls.widthRange.contains(CGFloat(typed)), abs(CGFloat(typed) - width) >= 0.01 {
            onCommit(CGFloat(typed))
        } else {
            text = Self.format(width)
        }
    }

    static func format(_ width: CGFloat) -> String {
        let rounded = (Double(width) * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
}

/// 5–100%, with the value beside it; reports the value when it's let go.
private struct PercentSlider: View {
    let value: Double
    let onCommit: (Double) -> Void
    @State private var shown: Double = 1
    @State private var dragging = false

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $shown, in: 0.05...1, step: 0.05) { editing in
                dragging = editing
                if !editing, abs(shown - value) > 0.001 { onCommit(shown) }
            }
            .frame(width: 150)
            Text("\(Int((shown * 100).rounded()))%")
                .font(.system(size: 12).monospacedDigit())
                .frame(width: 36, alignment: .trailing)
        }
        .onAppear { shown = value }
        .onChange(of: value) { _, new in if !dragging { shown = new } }
    }
}
