import SwiftUI

/// Thickness (presets or any value), opacity and, for areas, outline and fill: in a
/// tool's style popover and in a selected annotation's bar. Shows the values given and
/// reports choices (a slider when it's let go, so a drag is one change).
struct StyleControls: View {
    var showsWidth: Bool
    var showsArea: Bool
    var lineWidth: CGFloat
    var opacity: Double
    var outlined: Bool
    var filled: Bool
    var fillOpacity: Double
    var onWidth: (CGFloat) -> Void
    var onOpacity: (Double) -> Void
    var onOutline: (Bool) -> Void
    var onFill: (Bool) -> Void
    var onFillOpacity: (Double) -> Void

    static let widthPresets: [CGFloat] = [1, 2, 4, 8]
    static let widthRange: ClosedRange<CGFloat> = 0.25...50

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsWidth && outlined {
                SectionLabel("Thickness")
                HStack(spacing: 4) {
                    ForEach(Self.widthPresets, id: \.self) { width in
                        Button { onWidth(width) } label: {
                            Circle().fill(Color.primary)
                                .frame(width: 3 + width, height: 3 + width)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.chrome(active: abs(lineWidth - width) < 0.01))
                        .help("\(Int(width)) pt")
                    }
                    WidthField(width: lineWidth, onCommit: onWidth)
                        .padding(.leading, 4)
                }
            }

            SectionLabel("Opacity")
            PercentSlider(value: opacity, onCommit: onOpacity)

            if showsArea {
                SectionLabel("Outline and Fill")
                // An area keeps an outline or a fill: the last one on stays on.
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
                PercentSlider(value: fillOpacity, onCommit: onFillOpacity)
                    .disabled(!filled)
                    .opacity(filled ? 1 : 0.4)
                    .help("The fill's opacity")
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
        if let typed, StyleControls.widthRange.contains(CGFloat(typed)), abs(CGFloat(typed) - width) >= 0.01 {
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
