import AppKit
import ScreenCaptureKit

/// Bildschirmfotos über ScreenCaptureKit. Die eigenen Fenster der App werden ausgeschlossen,
/// das Ergebnis bleibt nur im Arbeitsspeicher. Braucht die Berechtigung „Bildschirmaufnahme“.
enum ScreenCapture {
    enum CaptureError: LocalizedError {
        case noPermission, noDisplay, failed(String)
        var errorDescription: String? {
            switch self {
            case .noPermission: return tr("Keine Berechtigung für Bildschirmaufnahmen. Erteile sie unter Systemeinstellungen → Datenschutz & Sicherheit → Bildschirm- & Systemaudioaufnahme und starte die App neu.", "No permission for screen recording. Grant it under System Settings → Privacy & Security → Screen & System Audio Recording.")
            case .noDisplay: return tr("Kein Bildschirm gefunden.", "No display found.")
            case .failed(let s): return tr("Bildschirmfoto fehlgeschlagen: \(s)", "Screenshot failed: \(s)")
            }
        }
    }

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    static func requestPermission() { CGRequestScreenCaptureAccess() }

    /// Nimmt den ganzen Bildschirm `screen` auf, ohne die Fenster dieser App.
    static func captureScreen(_ screen: NSScreen) async throws -> CGImage {
        guard hasPermission else { throw CaptureError.noPermission }
        guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
            throw CaptureError.noDisplay
        }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.noPermission
        }
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else { throw CaptureError.noDisplay }

        // Alle Fenster dieser App ausschließen (Chatfenster, Auswahl-Overlay).
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)

        let config = SCStreamConfiguration()
        let scale = screen.backingScaleFactor
        config.width = Int(CGFloat(display.width) * scale)
        config.height = Int(CGFloat(display.height) * scale)
        config.showsCursor = false
        config.captureResolution = .best
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            throw CaptureError.failed(error.localizedDescription)
        }
    }
}

/// Vollbild-Overlay mit eingefrorenem Bildschirmfoto, auf dem man einen Bereich aufzieht.
final class RegionSelector {
    private var window: NSWindow?
    private var completion: ((CGImage?) -> Void)?

    func select(on screen: NSScreen, image: CGImage, completion: @escaping (CGImage?) -> Void) {
        self.completion = completion
        let view = RegionSelectionView(frame: NSRect(origin: .zero, size: screen.frame.size), image: image)
        view.onFinish = { [weak self] rect in self?.finish(rect: rect, image: image, viewSize: screen.frame.size) }

        let w = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        // Unter der Menüleiste, damit das Geist-Symbol (Punkte) sichtbar bleibt; über allen Fenstern und dem Dock.
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        w.isOpaque = true
        w.backgroundColor = .black
        w.hasShadow = false
        w.ignoresMouseEvents = false
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.contentView = view
        w.setFrame(screen.frame, display: true)
        w.acceptsMouseMovedEvents = true
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(view)
        w.invalidateCursorRects(for: view)
        NSCursor.crosshair.push()
        NSCursor.crosshair.set()
        window = w
    }

    private func finish(rect: NSRect?, image: CGImage, viewSize: NSSize) {
        NSCursor.pop()
        window?.orderOut(nil)
        window = nil
        guard let rect, rect.width >= 4, rect.height >= 4 else { completion?(nil); completion = nil; return }
        // Ansichtskoordinaten (Ursprung unten links) → Bildpixel (Ursprung oben links).
        let sx = CGFloat(image.width) / viewSize.width
        let sy = CGFloat(image.height) / viewSize.height
        let pixelRect = CGRect(x: rect.minX * sx, y: (viewSize.height - rect.maxY) * sy,
                               width: rect.width * sx, height: rect.height * sy).integral
        completion?(image.cropping(to: pixelRect))
        completion = nil
    }
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private final class RegionSelectionView: NSView {
    let image: CGImage
    var onFinish: ((NSRect?) -> Void)?
    private var start: NSPoint?
    private var current: NSPoint?

    init(frame: NSRect, image: CGImage) {
        self.image = image
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Fadenkreuz-Cursor über der ganzen Fläche, auch wenn macOS die Cursor-Rechtecke neu setzt.
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func mouseMoved(with event: NSEvent) { NSCursor.crosshair.set() }

    private var selection: NSRect? {
        guard let start, let current else { return nil }
        return NSRect(x: min(start.x, current.x), y: min(start.y, current.y),
                      width: abs(start.x - current.x), height: abs(start.y - current.y))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.draw(image, in: bounds)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
        if let sel = selection {
            // Abdunkeln außerhalb der Auswahl
            ctx.addRect(bounds); ctx.addRect(sel)
            ctx.fillPath(using: .evenOdd)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(sel.insetBy(dx: 0.5, dy: 0.5))
            let label = "\(Int(sel.width)) × \(Int(sel.height))" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                                                        .foregroundColor: NSColor.white]
            label.draw(at: NSPoint(x: sel.minX + 4, y: max(4, sel.minY - 16)), withAttributes: attrs)
        } else {
            ctx.fill(bounds)
            let hint = tr("Bereich aufziehen · Esc bricht ab", "Drag to select an area · Esc cancels") as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .medium),
                                                        .foregroundColor: NSColor.white]
            let size = hint.size(withAttributes: attrs)
            hint.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.maxY - 80), withAttributes: attrs)
        }
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil); current = start; needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil); needsDisplay = true
        NSCursor.crosshair.set()
    }
    override func mouseUp(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        onFinish?(selection)
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onFinish?(nil) } else { super.keyDown(with: event) }
    }
}
