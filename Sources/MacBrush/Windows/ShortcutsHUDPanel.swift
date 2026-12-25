import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class ShortcutsHUDPanel: NSPanel {
    private let state: AnnotationState
    private let glassView: GlassBackgroundView
    private let hostingView: NSHostingView<ShortcutsHUDView>

    init(state: AnnotationState) {
        self.state = state
        self.glassView = GlassBackgroundView(cornerRadius: 20, isCapsule: false, tintAlpha: 0.76)
        self.hostingView = NSHostingView(rootView: ShortcutsHUDView(state: state))
        if #available(macOS 13.0, *) {
            self.hostingView.sizingOptions = [.intrinsicContentSize]
        }

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 360),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 3)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false

        glassView.frame = NSRect(x: 0, y: 0, width: 680, height: 360)
        hostingView.frame = glassView.bounds
        hostingView.autoresizingMask = [.width, .height]
        glassView.addSubview(hostingView)
        self.contentView = glassView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        state.setShortcutsHUDVisible(false)
    }

    override func keyDown(with event: NSEvent) {
        let chars = event.charactersIgnoringModifiers ?? ""
        if Int(event.keyCode) == kVK_Escape || chars == "/" || chars == "?" {
            state.setShortcutsHUDVisible(false)
            return
        }
        super.keyDown(with: event)
    }

    func center(on screen: NSScreen) {
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let size = CGSize(
            width: ceil(max(500, fittingSize.width)),
            height: ceil(max(300, fittingSize.height))
        )
        let visible = screen.visibleFrame
        let origin = CGPoint(
            x: (visible.midX - size.width * 0.5).rounded(),
            y: (visible.midY - size.height * 0.5).rounded()
        )
        setFrame(NSRect(origin: origin, size: size), display: true)
        invalidateShadow()
    }
}
