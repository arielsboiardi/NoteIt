import SwiftUI

extension View {
    /// Shows `content` under this view while `isPresented` is true. On the Mac it hangs from
    /// the button like a menu (the menu background, no arrow) and closes on a click
    /// elsewhere or Escape; on iPad it's a popover.
    func dropDown<Content: View>(isPresented: Binding<Bool>,
                                 @ViewBuilder content: @escaping () -> Content) -> some View {
        let close = CloseDropDown { isPresented.wrappedValue = false }
        #if os(macOS)
        return background(DropDownAnchor(isPresented: isPresented) {
            content().environment(\.closeDropDown, close)
        })
        #else
        return popover(isPresented: isPresented, arrowEdge: .bottom) {
            content().environment(\.closeDropDown, close)
        }
        #endif
    }
}

/// Closes the drop-down a view is in (a menu row, once picked).
struct CloseDropDown {
    let action: () -> Void
    func callAsFunction() { action() }
}

extension EnvironmentValues {
    @Entry var closeDropDown = CloseDropDown {}
}

#if os(macOS)
import AppKit

private struct DropDownAnchor<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let content: () -> Content

    func makeCoordinator() -> DropDownController { DropDownController() }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ anchor: NSView, context: Context) {
        let controller = context.coordinator
        controller.onClose = { [$isPresented] in $isPresented.wrappedValue = false }
        if isPresented {
            controller.show(AnyView(content()), under: anchor)
        } else {
            controller.close()
        }
    }

    static func dismantleNSView(_ anchor: NSView, coordinator: DropDownController) {
        coordinator.close()
    }
}

/// A borderless panel that can still take typing (the thickness field).
private final class DropDownPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class DropDownController {
    var onClose: () -> Void = {}
    private var panel: DropDownPanel?
    private var hosting: NSHostingView<AnyView>?
    private weak var anchor: NSView?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []

    private static let gap: CGFloat = 4
    private static let radius: CGFloat = 8

    func show(_ content: AnyView, under anchor: NSView) {
        self.anchor = anchor
        let root = AnyView(content
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] size in self?.place(size: size) })
        if let hosting {
            hosting.rootView = root
            return
        }
        guard let parent = anchor.window else { return }

        let hosting = NSHostingView(rootView: root)
        let size = hosting.fittingSize
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .menu
        background.state = .active
        background.blendingMode = .behindWindow
        background.maskImage = Self.roundedMask(radius: Self.radius)
        hosting.frame = background.bounds
        hosting.autoresizingMask = [.width, .height]
        background.addSubview(hosting)

        let panel = DropDownPanel(contentRect: background.frame, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.contentView = background
        self.panel = panel
        self.hosting = hosting

        place(size: size)
        parent.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)
        watch(parent: parent)
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        self.panel = nil
        hosting = nil
    }

    /// Left-aligned under the anchor (above it when there's no room), inside the screen.
    private func place(size: CGSize) {
        guard let panel, let anchor, let window = anchor.window else { return }
        let rect = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? rect
        var origin = NSPoint(x: rect.minX, y: rect.minY - Self.gap - size.height)
        if origin.y < screen.minY { origin.y = rect.maxY + Self.gap }
        origin.x = min(max(origin.x, screen.minX + 4), screen.maxX - size.width - 4)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func watch(parent: NSWindow) {
        // A click outside closes it, except on its own button (which toggles it) and in
        // the colour panel its colour well opens.
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel else { return event }
            if event.window === panel || event.window is NSColorPanel { return event }
            if let anchor = self.anchor, event.window === anchor.window,
               anchor.bounds.contains(anchor.convert(event.locationInWindow, from: nil)) {
                return event
            }
            self.dismiss()
            return event
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event } // Escape
            self?.dismiss()
            return nil
        } as Any)
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            self?.dismiss()
        }) {
            monitors.append(global)
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.dismiss()
        })
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: parent, queue: .main) { [weak self] _ in
            self?.dismiss()
        })
    }

    private func dismiss() {
        close()
        let onClose = onClose
        DispatchQueue.main.async { onClose() }
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
#endif
