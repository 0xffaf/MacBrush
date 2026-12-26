import AppKit
import Foundation

@MainActor
final class AnnotationPanel: NSPanel {
    let canvasView: CanvasView
    private(set) var isDrawingActive: Bool = false

    init(screen: NSScreen, state: AnnotationState) {
        let localBounds = CGRect(origin: .zero, size: screen.frame.size)
        self.canvasView = CanvasView(frame: localBounds, state: state)

        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.level = .screenSaver
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.acceptsMouseMovedEvents = true
        self.ignoresMouseEvents = true
        self.contentView = canvasView
        self.orderFrontRegardless()
    }

    override var canBecomeKey: Bool {
        isDrawingActive
    }

    override var canBecomeMain: Bool {
        false
    }

    func setDrawingActive(_ active: Bool) {
        isDrawingActive = active
        ignoresMouseEvents = !active
        if active {
            makeKeyAndOrderFront(nil)
            makeFirstResponder(canvasView)
        } else {
            resignKey()
        }
        canvasView.resetCursorIfNeeded()
        canvasView.needsDisplay = true
    }

    func updateFrame(to screen: NSScreen) {
        setFrame(screen.frame, display: true)
        canvasView.frame = CGRect(origin: .zero, size: screen.frame.size)
        canvasView.needsDisplay = true
    }
}
