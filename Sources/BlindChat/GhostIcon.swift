import AppKit

/// Menüleisten-Symbol: ein kleiner Geist mit Augenbinde, als Template-Bild
/// (passt sich automatisch an helle und dunkle Menüleiste an).
enum GhostIcon {
    static func make(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = rect.width / 18
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Körper: oben halbrund, unten drei Wellen
            let body = NSBezierPath()
            body.lineWidth = 1.5 * s
            body.lineJoinStyle = .round
            body.lineCapStyle = .round
            let left = 4 * s, right = 14 * s, bottom = 3.2 * s, shoulder = 11.3 * s
            body.move(to: NSPoint(x: left, y: bottom))
            body.line(to: NSPoint(x: left, y: shoulder))
            body.appendArc(withCenter: NSPoint(x: 9 * s, y: shoulder), radius: 5 * s, startAngle: 180, endAngle: 0, clockwise: true)
            body.line(to: NSPoint(x: right, y: bottom))
            let w = (right - left) / 3
            for i in 0..<3 {
                let x0 = right - CGFloat(i) * w
                body.curve(to: NSPoint(x: x0 - w, y: bottom),
                           controlPoint1: NSPoint(x: x0 - w * 0.2, y: bottom - 2.2 * s),
                           controlPoint2: NSPoint(x: x0 - w * 0.8, y: bottom - 2.2 * s))
            }
            body.close()
            body.stroke()

            // Augenbinde: breites Band über die Augenhöhe, etwas über den Rand hinaus
            let band = NSBezierPath(roundedRect: NSRect(x: 2.6 * s, y: 9.4 * s, width: 12.8 * s, height: 2.8 * s),
                                    xRadius: 1 * s, yRadius: 1 * s)
            band.fill()

            // Knoten mit zwei Bandenden rechts
            let tails = NSBezierPath()
            tails.lineWidth = 1.4 * s
            tails.lineCapStyle = .round
            tails.move(to: NSPoint(x: 15.2 * s, y: 10.8 * s))
            tails.line(to: NSPoint(x: 17 * s, y: 8.2 * s))
            tails.move(to: NSPoint(x: 15.2 * s, y: 10.8 * s))
            tails.line(to: NSPoint(x: 17.3 * s, y: 11.4 * s))
            tails.stroke()

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "blindchat"
        return image
    }
}
