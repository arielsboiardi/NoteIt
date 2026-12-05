import SwiftUI

/// The main bar, as three islands floating on the canvas: panels and pages on the left,
/// View/Annotate in the middle, zoom on the right.
///
/// The islands never overlap. As the space narrows the middle one first slides off centre,
/// then the bar drops to tighter versions (no page count, no zoom buttons, tighter tool
/// buttons, then no page field).
struct TopBar: View {
    @ObservedObject var editor: EditorState

    static let islandHeight: CGFloat = 46
    /// Room between an island's edge and its first and last controls.
    static let islandInset: CGFloat = 10
    static let topPadding: CGFloat = 12
    static let bottomPadding: CGFloat = 12
    /// The whole bar, islands and the space around them.
    static let height = topPadding + islandHeight + bottomPadding

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(.regular)
            bar(.compact)
            bar(.tight)
        }
        .padding(.top, Self.topPadding)
        .padding(.bottom, Self.bottomPadding)
    }

    private func bar(_ density: BarDensity) -> some View {
        FloatingBarLayout(spacing: Theme.islandMargin) {
            HStack(spacing: 4) {
                Button {
                    editor.showsSidebar.toggle()
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .buttonStyle(.chrome(active: editor.showsSidebar && !editor.showsPageOverview))
                .disabled(editor.showsPageOverview)
                .help("Sidebar")

                if density != .tight {
                    Button {
                        editor.showsPageOverview.toggle()
                    } label: {
                        Image(systemName: "square.grid.2x2")
                    }
                    .buttonStyle(.chrome(active: editor.showsPageOverview))
                    .help("Page Overview")

                    PageField(editor: editor, showsCount: density == .regular)
                        .padding(.leading, 8)
                        .padding(.trailing, 4)
                }
            }
            .padding(.horizontal, Self.islandInset)
            .frame(height: Self.islandHeight)
            .fixedSize()
            .island()

            ModeSwitch(editor: editor)
                .environment(\.chromeButtonPadding, density == .tight ? 5 : 8)
                .frame(height: Self.islandHeight)
                .fixedSize()
                .island()

            ZoomControl(editor: editor, showsButtons: density == .regular)
                .padding(.horizontal, Self.islandInset)
                .frame(height: Self.islandHeight)
                .fixedSize()
                .island()
        }
    }
}

private enum BarDensity {
    case regular, compact, tight
}

/// Left, middle and right islands: the middle one centred when there is room, otherwise
/// moved over just far enough not to touch its neighbours.
private struct FloatingBarLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let ideal = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(subviews.count - 1, 0))
        // With no width proposed (as `ViewThatFits` asks), report the width it needs.
        return CGSize(width: proposal.width ?? ideal, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let (left, middle, right) = (sizes[0], sizes[1], sizes[2])
        let y = bounds.midY
        subviews[0].place(at: CGPoint(x: bounds.minX, y: y), anchor: .leading, proposal: ProposedViewSize(left))
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: y), anchor: .trailing, proposal: ProposedViewSize(right))
        let earliest = bounds.minX + left.width + spacing
        let latest = bounds.maxX - right.width - spacing - middle.width
        let centred = bounds.midX - middle.width / 2
        let x = max(earliest, min(centred, latest))
        subviews[1].place(at: CGPoint(x: x, y: y), anchor: .leading, proposal: ProposedViewSize(middle))
    }
}

/// View | Annotate as pills: the selected mode opens up in place to show its tools,
/// the other shrinks to its name. No second toolbar row.
private struct ModeSwitch: View {
    @ObservedObject var editor: EditorState
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 4) {
            ForEach(EditorMode.allCases) { mode in
                let selected = editor.mode == mode
                HStack(spacing: 2) {
                    Button(mode.title) { editor.mode = mode }
                        .buttonStyle(ModeButtonStyle(selected: selected))

                    if selected {
                        Separator(vertical: true)
                            .frame(height: 16)
                            .padding(.horizontal, 3)
                        Group {
                            switch mode {
                            case .read: ViewTools(editor: editor)
                            case .annotate: AnnotateTools(editor: editor)
                            }
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
                    }
                }
                .padding(.horizontal, selected ? 3 : 0)
                .padding(.vertical, 2)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.hover)
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .animation(.snappy(duration: 0.25), value: editor.mode)
    }
}

private struct ModeButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .padding(.horizontal, selected ? 9 : 15)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// View mode: Select, Hand, and split buttons for the loupe and page colours
/// (click toggles, ▾ opens the options).
private struct ViewTools: View {
    @ObservedObject var editor: EditorState
    @AppStorage(ReadingSettings.handSelectsTextKey) private var handSelectsText = true
    @AppStorage(ReadingSettings.handSelectsAnnotationsKey) private var handSelectsAnnotations = false

    var body: some View {
        HStack(spacing: 3) {
            Button { editor.toggle(.select) } label: { Image(systemName: "cursorarrow").frame(width: 20) }
                .buttonStyle(.chrome(active: editor.tool == .select))
                .help("Select: select text and annotations")

            SplitToolButton(systemImage: "hand.raised", isActive: editor.tool == .hand,
                            help: "Hand: drag to move the page") {
                editor.toggle(.hand)
            } menu: {
                DropMenuRow("Select Text Under the Pointer", checked: handSelectsText) { handSelectsText.toggle() }
                DropMenuRow("Select Annotations", checked: handSelectsAnnotations) { handSelectsAnnotations.toggle() }
            }

            #if os(macOS)
            SplitToolButton(systemImage: "plus.magnifyingglass", isActive: editor.showsLoupe,
                            help: "Loupe: magnify around the pointer (⌃⌘L)") {
                editor.showsLoupe.toggle()
            } menu: {
                DropMenuRow("Show Loupe", checked: editor.showsLoupe) { editor.showsLoupe.toggle() }
                DropMenuDivider()
                DropMenuHeader("Shape")
                ForEach(LoupeShape.allCases) { shape in
                    DropMenuRow(shape.title, systemImage: shape.systemImage, checked: editor.loupeShape == shape) {
                        editor.loupeShape = shape
                    }
                }
                DropMenuHeader("Magnification")
                ForEach(ReadingSettings.magnifications, id: \.self) { value in
                    DropMenuRow(value.formatted(.number.precision(.fractionLength(0...1))) + "×",
                                  checked: editor.loupeMagnification == value) {
                        editor.loupeMagnification = value
                    }
                }
            }

            SplitToolButton(systemImage: "circle.lefthalf.filled", isActive: editor.pageAppearance != .normal,
                            help: "Page colours: dark, sepia, solarized (⌃⌘I)") {
                editor.togglePageAppearance()
            } menu: {
                ForEach(PageAppearance.allCases) { appearance in
                    DropMenuRow(appearance.title, checked: editor.pageAppearance == appearance) {
                        editor.pageAppearance = appearance
                    }
                }
            }
            #endif
        }
    }
}

/// A tool button with a small ▾ that opens its options.
private struct SplitToolButton<MenuContent: View>: View {
    let systemImage: String
    let isActive: Bool
    let help: String
    let action: () -> Void
    @ViewBuilder let menu: () -> MenuContent

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) { Image(systemName: systemImage).frame(width: 20) }
                .buttonStyle(.chrome(active: isActive))
                .help(help)
            DropMenuButton(help: "Options", horizontalPadding: 2) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 9, height: 20)
            } content: {
                menu()
            }
        }
    }
}

/// Annotate mode: the annotation tools and the active tool's colour.
private struct AnnotateTools: View {
    @ObservedObject var editor: EditorState
    @State private var showsStyle = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(AnnotationTool.annotateTools) { tool in
                if tool == .ink {
                    // The Pen draws freehand or places the points of a smooth line.
                    SplitToolButton(systemImage: editor.penStroke.systemImage, isActive: editor.tool == .ink,
                                    help: "\(help(for: tool)): \(editor.penStroke.help)") {
                        editor.toggle(.ink)
                    } menu: {
                        ForEach(PenStroke.allCases) { stroke in
                            DropMenuRow(stroke.title, systemImage: stroke.systemImage,
                                          checked: editor.penStroke == stroke) {
                                editor.penStroke = stroke
                            }
                        }
                    }
                } else if tool == .area {
                    AreaToolButton(editor: editor, help: help(for: tool))
                } else {
                    Button { editor.toggle(tool) } label: { Image(systemName: tool.systemImage).frame(width: 20) }
                        .buttonStyle(.chrome(active: editor.tool == tool))
                        .help(help(for: tool))
                }
            }

            Button { showsStyle.toggle() } label: {
                Circle()
                    .fill(Color(styledTool == .text ? editor.styledTextBox?.textColor ?? style.color : style.color))
                    .overlay(Circle().stroke(Color.primary.opacity(0.2), lineWidth: 0.5))
                    .frame(width: 14, height: 14)
                    .frame(width: 20)
            }
            .buttonStyle(.chrome(active: showsStyle))
            .help("Colour")
            .dropDown(isPresented: $showsStyle) {
                StylePopover(editor: editor, tool: styledTool)
            }

            if styledTool == .text {
                // A selected text box (or the one being typed in) shows and takes the
                // settings; the Text tool takes them too, for the next box.
                let box = editor.styledTextBox
                TextStyleRow(font: box?.textBoxFont ?? style.textFont,
                             alignment: box?.textBoxAlignment ?? style.alignment,
                             background: box.map { $0.textBoxBackground } ?? style.background,
                             onFont: { font in
                                 changeStyle { $0.textFont = font }
                                 if let box { editor.styleTextBox(box, actionName: "Change Font") { $0.setTextBoxFont(font) } }
                             },
                             onAlignment: { alignment in
                                 changeStyle { $0.alignment = alignment }
                                 if let box {
                                     editor.styleTextBox(box, actionName: "Change Alignment") { $0.setTextBoxAlignment(alignment) }
                                 }
                             },
                             onBackground: { background in
                                 changeStyle { $0.background = background }
                                 if let box {
                                     editor.styleTextBox(box, actionName: "Change Background") { $0.setTextBoxBackground(background) }
                                 }
                             })
            }
            if styledTool == .ink {
                LineStyleButton(width: style.width, dash: style.dash, opacity: style.opacity,
                                onWidth: { width in changeStyle { $0.width = width } },
                                onDash: { dash in changeStyle { $0.dash = dash } },
                                onOpacity: { opacity in changeStyle { $0.opacity = opacity } })
            }
        }
    }

    private func changeStyle(_ update: (inout ToolStyle) -> Void) {
        var updated = style
        update(&updated)
        editor.setStyle(updated, for: styledTool)
    }

    private func help(for tool: AnnotationTool) -> String {
        tool.shortcut.map { "\(tool.title) (⌃⌘\($0.character))" } ?? tool.title
    }

    /// With no tool picked, the colour button shows (and sets) the highlighter's colour;
    /// with a text box selected, the text's.
    private var styledTool: AnnotationTool {
        editor.styledTextBox != nil ? .text : editor.tool.isViewTool ? .highlight : editor.tool
    }
    private var style: ToolStyle { editor.style(for: styledTool) }
}

/// The tool's colour. Marks and notes have no line style: their opacity is part of the colour.
private struct StylePopover: View {
    @ObservedObject var editor: EditorState
    let tool: AnnotationTool

    var body: some View {
        let style = editor.style(for: tool)
        let box = tool == .text ? editor.styledTextBox : nil
        // Text has no opacity; its colours are dark ones.
        let allowsOpacity = !tool.usesWidth && tool != .text
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("\(tool.title) colour")
            ColorDots(selection: box?.textColor ?? (allowsOpacity ? style.platformColor : style.color), size: 18,
                      allowsOpacity: allowsOpacity,
                      presets: tool == .text ? ColorPreset.text : ColorPreset.markup) { color in
                var updated = style
                updated.color = color.withAlphaComponent(1)
                if allowsOpacity { updated.opacity = Double(color.alphaValue) }
                // Without an outline, the fill is all there is to colour.
                if tool == .area && !updated.outline { updated.fillColor = nil }
                editor.setStyle(updated, for: tool)
                if let box {
                    editor.styleTextBox(box, actionName: "Change Text Colour") { $0.fontColor = color.withAlphaComponent(1) }
                }
            }
        }
        .padding(14)
    }
}

/// The Area tool, showing whether it draws an outline, a fill or both; its menu turns
/// them on and off and sets them, as in a selected area's bar.
private struct AreaToolButton: View {
    @ObservedObject var editor: EditorState
    let help: String
    @State private var showsParts = false

    var body: some View {
        let style = editor.style(for: .area)
        HStack(spacing: 0) {
            Button { editor.toggle(.area) } label: { Image(systemName: style.areaSystemImage).frame(width: 20) }
                .buttonStyle(.chrome(active: editor.tool == .area))
                .help(help)
            Button { showsParts.toggle() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 9, height: 20)
            }
            .buttonStyle(ChromeButtonStyle(isActive: showsParts, horizontalPadding: 2))
            .help("Outline and fill")
            .dropDown(isPresented: $showsParts) {
                AreaParts(
                    outlined: style.outline, filled: style.fill,
                    width: style.width, dash: style.dash,
                    opacity: style.opacity, fillOpacity: style.fillOpacity,
                    fillColor: style.fillColor, outlineColor: style.color,
                    onOutline: { on in change { $0.outline = on } },
                    onFill: { on in change { $0.fill = on } },
                    onWidth: { width in change { $0.width = width } },
                    onDash: { dash in change { $0.dash = dash } },
                    onOpacity: { opacity in change { $0.opacity = opacity } },
                    onFillOpacity: { opacity in change { $0.fillOpacity = opacity } },
                    onFillColor: { fill in change { $0.fillColor = fill } })
                    .padding(14)
            }
        }
    }

    /// Changes the Area tool's style and picks the tool. An area keeps an outline or a fill.
    private func change(_ update: (inout ToolStyle) -> Void) {
        var style = editor.style(for: .area)
        update(&style)
        guard style.outline || style.fill else { return }
        editor.setStyle(style, for: .area)
        if editor.tool != .area { editor.toggle(.area) }
    }
}

/// "12 / 40" with an editable page number.
private struct PageField: View {
    @ObservedObject var editor: EditorState
    var showsCount = true
    @State private var text = ""

    var body: some View {
        HStack(spacing: 4) {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 13).monospacedDigit())
                .frame(width: 38)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.field))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.separator))
                .onSubmit {
                    if let number = Int(text), (1...editor.pageCount).contains(number) {
                        editor.go(toPage: number - 1)
                    }
                    text = "\(editor.currentPageIndex + 1)"
                }
            if showsCount {
                Text("/ \(editor.pageCount)")
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .help("Page \(editor.currentPageIndex + 1) of \(editor.pageCount)")
        .onAppear { text = "\(editor.currentPageIndex + 1)" }
        .onChange(of: editor.currentPageIndex) { _, index in text = "\(index + 1)" }
    }
}

private struct ZoomControl: View {
    @ObservedObject var editor: EditorState
    /// Without the − and + buttons (narrow windows), zooming in and out moves into the menu.
    var showsButtons = true

    var body: some View {
        HStack(spacing: 3) {
            if showsButtons {
                PageLayoutButton(editor: editor)
                Separator(vertical: true)
                    .frame(height: 18)
                    .padding(.horizontal, 3)
                Button { editor.zoom(by: 0.8) } label: { Image(systemName: "minus") }
                    .buttonStyle(.chrome)
                    .help("Zoom Out")
            }

            DropMenuButton {
                Text("\(editor.zoomPercent)%")
                    .font(.system(size: 13).monospacedDigit())
                    .frame(minWidth: 44)
            } content: {
                if !showsButtons {
                    DropMenuRow("Zoom In") { editor.zoom(by: 1.25) }
                    DropMenuRow("Zoom Out") { editor.zoom(by: 0.8) }
                    DropMenuDivider()
                }
                DropMenuRow("Fit Width") { editor.zoomToFit() }
                DropMenuRow("Actual Size") { editor.setZoom(1) }
                DropMenuDivider()
                ForEach([50, 75, 100, 125, 150, 200, 300], id: \.self) { percent in
                    DropMenuRow("\(percent)%", checked: editor.zoomPercent == percent) {
                        editor.setZoom(CGFloat(percent) / 100)
                    }
                }
                if !showsButtons {
                    // The layout button is hidden in narrow windows; the choice lives here then.
                    DropMenuDivider()
                    PageLayoutRows(editor: editor)
                }
            }

            if showsButtons {
                Button { editor.zoom(by: 1.25) } label: { Image(systemName: "plus") }
                    .buttonStyle(.chrome)
                    .help("Zoom In")
            }
        }
    }
}

/// Single page, two pages, or two pages with the cover: a button showing the current
/// layout that opens the choices.
private struct PageLayoutButton: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        DropMenuButton(help: "Page Layout: \(editor.pageLayout.title)") {
            Image(systemName: editor.pageLayout.systemImage)
                .frame(width: 20)
        } content: {
            PageLayoutRows(editor: editor)
        }
    }
}

/// The three page layouts as a checkmarked list, for menus.
struct PageLayoutRows: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        ForEach(PageLayout.allCases) { layout in
            DropMenuRow(layout.title, systemImage: layout.systemImage, checked: editor.pageLayout == layout) {
                editor.pageLayout = layout
            }
        }
    }
}
