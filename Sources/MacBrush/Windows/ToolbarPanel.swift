import AppKit
import SwiftUI

/// Fixed-size main floating capsule toolbar.
/// Never resizes when drawers open, toasts appear, or lineWidth scrolls — eliminating all flicker.
@MainActor
final class ToolbarPanel: NSPanel {
    private let glassView: GlassBackgroundView
    private let hostingView: NSHostingView<ToolbarMainBarView>
    var onMoved: (() -> Void)?

    init(state: AnnotationState) {
        self.glassView = GlassBackgroundView(cornerRadius: 20, isCapsule: true, tintAlpha: 0.64)
        self.hostingView = NSHostingView(rootView: ToolbarMainBarView(state: state))
        if #available(macOS 13.0, *) {
            self.hostingView.sizingOptions = [.intrinsicContentSize]
        }

        let initialSize = Self.measure(hosting: hostingView)
        super.init(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = false

        glassView.frame = NSRect(origin: .zero, size: initialSize)
        hostingView.frame = glassView.bounds
        hostingView.autoresizingMask = [.width, .height]
        glassView.addSubview(hostingView)
        self.contentView = glassView

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowDidMove),
            name: NSWindow.didMoveNotification,
            object: self
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    @objc private func handleWindowDidMove() {
        onMoved?()
    }

    func positionAtBottomCenter(of screen: NSScreen) {
        let size = Self.measure(hosting: hostingView)
        let visible = screen.visibleFrame
        let origin = CGPoint(
            x: (visible.midX - size.width * 0.5).rounded(),
            y: (visible.minY + 24).rounded()
        )
        setFrame(NSRect(origin: origin, size: size), display: true)
        invalidateShadow()
        onMoved?()
    }

    private static func measure(hosting: NSHostingView<ToolbarMainBarView>) -> CGSize {
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        if fitting.width > 10 && fitting.height > 10 {
            return CGSize(width: ceil(fitting.width), height: ceil(fitting.height))
        }
        return CGSize(width: 410, height: 39)
    }
}

/// Separate floating drawer panel anchored above (or below near screen top) the main toolbar.
@MainActor
final class DrawerPanel: NSPanel {
    private let glassView: GlassBackgroundView
    private let hostingView: NSHostingView<ToolbarDrawerContentView>
    private let state: AnnotationState

    init(state: AnnotationState) {
        self.state = state
        self.glassView = GlassBackgroundView(cornerRadius: 16, isCapsule: false, tintAlpha: 0.74)
        self.hostingView = NSHostingView(rootView: ToolbarDrawerContentView(state: state, drawer: .moreTools))
        if #available(macOS 13.0, *) {
            self.hostingView.sizingOptions = [.intrinsicContentSize]
        }

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = false

        glassView.frame = NSRect(x: 0, y: 0, width: 320, height: 200)
        hostingView.frame = glassView.bounds
        hostingView.autoresizingMask = [.width, .height]
        glassView.addSubview(hostingView)
        self.contentView = glassView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func update(for drawer: ToolbarDrawer?, anchoredTo anchorFrame: NSRect, on screen: NSScreen?) {
        guard let drawer else {
            orderOut(nil)
            return
        }

        hostingView.rootView = ToolbarDrawerContentView(state: state, drawer: drawer)
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let size = CGSize(
            width: ceil(max(180, fitting.width)),
            height: ceil(max(80, fitting.height))
        )

        let gap: CGFloat = 10
        var x = anchorFrame.midX - size.width * 0.5
        var y = anchorFrame.maxY + gap

        if let visible = screen?.visibleFrame {
            let minX = visible.minX + 8
            let maxX = max(minX, visible.maxX - size.width - 8)
            x = min(max(x, minX), maxX)

            if y + size.height > visible.maxY - 8 {
                y = max(visible.minY + 8, anchorFrame.minY - gap - size.height)
            }
        }

        let targetFrame = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        setFrame(targetFrame, display: true)
        glassView.layoutSubtreeIfNeeded()
        invalidateShadow()
        orderFrontRegardless()
    }

    func reposition(anchoredTo anchorFrame: NSRect, on screen: NSScreen?) {
        guard isVisible else { return }
        let size = frame.size
        let gap: CGFloat = 10
        var x = anchorFrame.midX - size.width * 0.5
        var y = anchorFrame.maxY + gap

        if let visible = screen?.visibleFrame {
            let minX = visible.minX + 8
            let maxX = max(minX, visible.maxX - size.width - 8)
            x = min(max(x, minX), maxX)
            if y + size.height > visible.maxY - 8 {
                y = max(visible.minY + 8, anchorFrame.minY - gap - size.height)
            }
        }

        setFrameOrigin(CGPoint(x: x.rounded(), y: y.rounded()))
    }
}

/// Separate click-through pill panel for transient status notifications.
@MainActor
final class ToastPanel: NSPanel {
    private let glassView: GlassBackgroundView
    private let hostingView: NSHostingView<ToastPillContentView>

    init() {
        self.glassView = GlassBackgroundView(cornerRadius: 14, isCapsule: true, tintAlpha: 0.78)
        self.hostingView = NSHostingView(rootView: ToastPillContentView(message: ""))
        if #available(macOS 13.0, *) {
            self.hostingView.sizingOptions = [.intrinsicContentSize]
        }

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 180, height: 28),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 3)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = true

        glassView.frame = NSRect(x: 0, y: 0, width: 180, height: 28)
        hostingView.frame = glassView.bounds
        hostingView.autoresizingMask = [.width, .height]
        glassView.addSubview(hostingView)
        self.contentView = glassView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func update(message: String?, anchoredTo anchorFrame: NSRect, on screen: NSScreen?) {
        guard let message, !message.isEmpty else {
            orderOut(nil)
            return
        }

        hostingView.rootView = ToastPillContentView(message: message)
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let size = CGSize(
            width: ceil(max(80, fitting.width)),
            height: ceil(max(26, fitting.height))
        )

        let gap: CGFloat = 10
        var x = anchorFrame.midX - size.width * 0.5
        var y = anchorFrame.maxY + gap

        if let visible = screen?.visibleFrame {
            let minX = visible.minX + 8
            let maxX = max(minX, visible.maxX - size.width - 8)
            x = min(max(x, minX), maxX)
            if y + size.height > visible.maxY - 8 {
                y = max(visible.minY + 8, anchorFrame.minY - gap - size.height)
            }
        }

        setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height), display: true)
        glassView.layoutSubtreeIfNeeded()
        invalidateShadow()
        orderFrontRegardless()
    }

    func reposition(anchoredTo anchorFrame: NSRect, on screen: NSScreen?) {
        guard isVisible else { return }
        let size = frame.size
        let gap: CGFloat = 10
        var x = anchorFrame.midX - size.width * 0.5
        var y = anchorFrame.maxY + gap

        if let visible = screen?.visibleFrame {
            let minX = visible.minX + 8
            let maxX = max(minX, visible.maxX - size.width - 8)
            x = min(max(x, minX), maxX)
            if y + size.height > visible.maxY - 8 {
                y = max(visible.minY + 8, anchorFrame.minY - gap - size.height)
            }
        }

        setFrameOrigin(CGPoint(x: x.rounded(), y: y.rounded()))
    }
}
