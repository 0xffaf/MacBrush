import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
enum SnapshotExporter {
    static func renderPNGData(from canvasView: CanvasView) -> Data? {
        let size = canvasView.bounds.size
        guard size.width >= 2, size.height >= 2 else { return nil }

        let scale = canvasView.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let pixelWidth = max(1, Int((size.width * scale).rounded()))
        let pixelHeight = max(1, Int((size.height * scale).rounded()))

        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        bitmap.size = size

        guard let nsContext = NSGraphicsContext(bitmapImageRep: bitmap) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsContext
        let cg = nsContext.cgContext
        cg.setAllowsAntialiasing(true)
        cg.setShouldAntialias(true)

        // Flip CGContext and bind a flipped NSGraphicsContext so both CoreGraphics paths
        // and NSAttributedString (text/step badges) render right-side up in exported PNGs.
        cg.translateBy(x: 0, y: size.height)
        cg.scaleBy(x: 1, y: -1)
        let flippedContext = NSGraphicsContext(cgContext: cg, flipped: true)
        NSGraphicsContext.current = flippedContext

        canvasView.renderForSnapshot(into: cg, bounds: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()

        return bitmap.representation(using: .png, properties: [:])
    }

    static func saveToFile(
        from canvasView: CanvasView,
        willPresentModal: (() -> Void)? = nil,
        didDismissModal: (() -> Void)? = nil
    ) {
        guard let pngData = renderPNGData(from: canvasView) else { return }

        let panel = NSSavePanel()
        panel.title = "保存标注快照"
        panel.prompt = "保存"
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = defaultFilename()

        willPresentModal?()
        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        didDismissModal?()

        if response == .OK, let url = panel.url {
            try? pngData.write(to: url, options: .atomic)
        }
    }

    @discardableResult
    static func copyToClipboard(from canvasView: CanvasView) -> Bool {
        guard let pngData = renderPNGData(from: canvasView),
              let image = NSImage(data: pngData) else {
            return false
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(pngData, forType: .png)
        pasteboard.writeObjects([image])
        return true
    }

    private static func defaultFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "MacBrush-\(formatter.string(from: Date())).png"
    }
}
