import AppKit
import SwiftUI

/// Kleines schwebendes Fenster. Kann Tastaturfokus bekommen, obwohl die App kein Dock-Icon hat.
final class ChatPanel: NSPanel {
    var onEscape: (() -> Void)?
    var onCommand: ((String) -> Bool)?

    init(content: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 380),
                   styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        standardWindowButton(.closeButton)?.isHidden = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        contentView = content
        // Fenster nicht in Bildschirmfreigaben/-aufnahmen anderer Apps zeigen.
        sharingType = .none
        minSize = NSSize(width: 320, height: 220)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Tastenkürzel abfangen, bevor das Textfeld sie bekommt.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.keyCode == 53 { // Esc
                onEscape?(); return
            }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods == .command, let key = event.charactersIgnoringModifiers?.lowercased(),
               let handler = onCommand, handler(key) {
                return
            }
        }
        super.sendEvent(event)
    }

    /// Mittig im oberen Drittel des Bildschirms mit dem Mauszeiger.
    func positionOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        let size = frame.size
        let x = vf.midX - size.width / 2
        let y = vf.minY + vf.height * 0.62 - size.height / 2
        setFrameOrigin(NSPoint(x: x.rounded(), y: max(vf.minY, min(y, vf.maxY - size.height)).rounded()))
    }
}
