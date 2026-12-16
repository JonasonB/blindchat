import AppKit
import SwiftUI

/// Kleines schwebendes Fenster. Kann Tastaturfokus bekommen, obwohl die App kein Dock-Icon hat.
final class ChatPanel: NSPanel {
    /// Bekommt jeden Tastendruck zuerst; `true` = als Kürzel verarbeitet.
    var onKey: ((NSEvent) -> Bool)?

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
        if event.type == .keyDown, let onKey, onKey(event) { return }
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

/// Hosting-View, die Dateien, Bilder und Text annimmt – über denselben Weg wie ⌘V.
final class DropHostingView<Content: View>: NSHostingView<Content> {
    var onDragChanged: ((Bool) -> Void)?
    var onDrop: ((NSPasteboard) -> Bool)?
    var accepts: ((NSPasteboard) -> Bool)?

    required init(rootView: Content) {
        super.init(rootView: rootView)
        registerForDraggedTypes(Attachments.dragTypes + [.string])
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard accepts?(sender.draggingPasteboard) == true else { return [] }
        onDragChanged?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        accepts?(sender.draggingPasteboard) == true ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { onDragChanged?(false) }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onDragChanged?(false)
        return onDrop?(sender.draggingPasteboard) ?? false
    }
}