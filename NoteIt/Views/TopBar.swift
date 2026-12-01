import SwiftUI

/// The main bar: panels and pages on the left, View/Annotate in the middle, zoom and search on the right.
struct TopBar: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        ZStack {
            HStack(spacing: 2) {
                Button {
                    editor.showsSidebar.toggle()
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .buttonStyle(.chrome(active: editor.showsSidebar && !editor.showsPageOverview))
                .disabled(editor.showsPageOverview)
                .help("Sidebar")

                Button {
                    editor.showsPageOverview.toggle()
                } label: {
                    Image(systemName: "square.grid.2x2")
                }
                .buttonStyle(.chrome(active: editor.showsPageOverview))
                .help("Page Overview")

                PageField(editor: editor)
                    .padding(.leading, 8)

                Spacer(minLength: 12)

                ZoomControl(editor: editor)

                Button {
                    editor.beginSearch()
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.chrome)
                .help("Search")

                #if os(iOS)
                Button {
                    editor.showsDocumentInfo = true
                } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.chrome)
                .help("Document Info")
                #endif
            }

            ModeSwitch(editor: editor)
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(Theme.bar)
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
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Theme.field)
                            .shadow(color: .black.opacity(0.14), radius: 0.5, y: 0.5)
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.hover))
        .animation(.snappy(duration: 0.25), value: editor.mode)
    }
}

private struct ModeButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .padding(.horizontal, selected ? 8 : 14)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// View mode: Select, Hand, and split buttons for the loupe and page colours
/// (click toggles, ▾ opens the options).
private struct ViewTools: View {
    @ObservedObject var editor: EditorState
    @AppStorage(ReadingSettings.handSelectsTextKey) private var handSelectsText = true

    var body: some View {
        HStack(spacing: 1) {
            Button { editor.toggle(.select) } label: { Image(systemName: "cursorarrow").frame(width: 18) }
                .buttonStyle(.chrome(active: editor.tool == .select))
                .help("Select: select text and annotations")

            SplitToolButton(systemImage: "hand.raised", isActive: editor.tool == .hand,
                            help: "Hand: drag to move the page") {
                editor.toggle(.hand)
            } menu: {
                Toggle("Select Text Under the Pointer", isOn: $handSelectsText)
            }

            #if os(macOS)
            SplitToolButton(systemImage: "plus.magnifyingglass", isActive: editor.showsLoupe,
                            help: "Loupe: magnify around the pointer (⌃⌘L)") {
                editor.showsLoupe.toggle()
            } menu: {
                Toggle("Show Loupe", isOn: $editor.showsLoupe)
                Divider()
                Picker("Shape", selection: $editor.loupeShape) {
                    ForEach(LoupeShape.allCases) { shape in
                        Label(shape.title, systemImage: shape.systemImage).tag(shape)
                    }
                }
                .pickerStyle(.inline)
                Picker("Magnification", selection: $editor.loupeMagnification) {
                    ForEach(ReadingSettings.magnifications, id: \.self) { value in
                        Text(value.formatted(.number.precision(.fractionLength(0...1))) + "×").tag(value)
                    }
                }
                .pickerStyle(.inline)
            }

            SplitToolButton(systemImage: "circle.lefthalf.filled", isActive: editor.pageAppearance != .normal,
                            help: "Page colours: dark, sepia, solarized (⌃⌘I)") {
                editor.togglePageAppearance()
            } menu: {
                Picker("Page Colours", selection: $editor.pageAppearance) {
                    ForEach(PageAppearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                }
                .pickerStyle(.inline)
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
            Button(action: action) { Image(systemName: systemImage).frame(width: 18) }
                .buttonStyle(.chrome(active: isActive))
                .help(help)
            Menu {
                menu()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 8, height: 18)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(ChromeButtonStyle(isActive: false, horizontalPadding: 2))
            .fixedSize()
            .help("Options")
        }
    }
}

/// Annotate mode: the annotation tools and the active tool's colour.
private struct AnnotateTools: View {
    @ObservedObject var editor: EditorState
    @State private var showsStyle = false

    var body: some View {
        HStack(spacing: 1) {
            ForEach(AnnotationTool.annotateTools) { tool in
                Button { editor.toggle(tool) } label: { Image(systemName: tool.systemImage).frame(width: 18) }
                    .buttonStyle(.chrome(active: editor.tool == tool))
                    .help(tool.shortcut.map { "\(tool.title) (⌃⌘\($0.character))" } ?? tool.title)
            }

            Button { showsStyle.toggle() } label: {
                Circle()
                    .fill(style.color.color)
                    .overlay(Circle().stroke(Color.primary.opacity(0.2), lineWidth: 0.5))
                    .frame(width: 13, height: 13)
                    .frame(width: 18)
            }
            .buttonStyle(.chrome(active: showsStyle))
            .help("Colour and thickness")
            .popover(isPresented: $showsStyle, arrowEdge: .bottom) {
                StylePopover(editor: editor, tool: styledTool)
            }
        }
    }

    /// With no tool picked, the colour button shows (and sets) the highlighter's colour.
    private var styledTool: AnnotationTool { editor.tool.isViewTool ? .highlight : editor.tool }
    private var style: ToolStyle { editor.style(for: styledTool) }
}

private struct StylePopover: View {
    @ObservedObject var editor: EditorState
    let tool: AnnotationTool

    var body: some View {
        let style = editor.style(for: tool)
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("\(tool.title) colour")
            ColorDots(selection: style.color, size: 16) { color in
                var updated = style
                updated.color = color
                editor.setStyle(updated, for: tool)
            }
            if tool.usesWidth {
                SectionLabel("Thickness")
                HStack(spacing: 4) {
                    ForEach([1.0, 2.0, 4.0, 8.0] as [CGFloat], id: \.self) { width in
                        Button {
                            var updated = style
                            updated.width = width
                            editor.setStyle(updated, for: tool)
                        } label: {
                            Circle().fill(Color.primary)
                                .frame(width: 3 + width, height: 3 + width)
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.chrome(active: style.width == width))
                        .help("\(Int(width)) pt")
                    }
                }
            }
        }
        .padding(14)
    }
}

/// "12 / 40" with an editable page number.
private struct PageField: View {
    @ObservedObject var editor: EditorState
    @State private var text = ""

    var body: some View {
        HStack(spacing: 4) {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 12).monospacedDigit())
                .frame(width: 34)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.field))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.separator))
                .onSubmit {
                    if let number = Int(text), (1...editor.pageCount).contains(number) {
                        editor.go(toPage: number - 1)
                    }
                    text = "\(editor.currentPageIndex + 1)"
                }
            Text("/ \(editor.pageCount)")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .onAppear { text = "\(editor.currentPageIndex + 1)" }
        .onChange(of: editor.currentPageIndex) { _, index in text = "\(index + 1)" }
    }
}

private struct ZoomControl: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        HStack(spacing: 0) {
            Button { editor.zoom(by: 0.8) } label: { Image(systemName: "minus") }
                .buttonStyle(.chrome)
                .help("Zoom Out")

            Menu {
                Button("Fit Width") { editor.zoomToFit() }
                Button("Actual Size") { editor.setZoom(1) }
                Divider()
                ForEach([50, 75, 100, 125, 150, 200, 300], id: \.self) { percent in
                    Button("\(percent)%") { editor.setZoom(CGFloat(percent) / 100) }
                }
            } label: {
                Text("\(editor.zoomPercent)%")
                    .font(.system(size: 12).monospacedDigit())
                    .frame(minWidth: 40)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.chrome)
            .fixedSize()

            Button { editor.zoom(by: 1.25) } label: { Image(systemName: "plus") }
                .buttonStyle(.chrome)
                .help("Zoom In")
        }
        .padding(.trailing, 6)
    }
}
