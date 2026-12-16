// Erzeugt Resources/AppIcon.icns: swiftc -o /tmp/make-icon scripts/make-icon.swift && (cd /tmp && ./make-icon && iconutil -c icns AppIcon.iconset -o AppIcon.icns)
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let k = CGFloat(px) / 1024
    // macOS-Iconraster: 824 × 824 auf 1024, Radius ~185, leichter Schatten
    let shape = NSBezierPath(roundedRect: NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k),
                             xRadius: 185 * k, yRadius: 185 * k)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 18 * k
    shadow.shadowOffset = NSSize(width: 0, height: -8 * k)
    shadow.set()
    NSGradient(starting: NSColor(white: 0.16, alpha: 1), ending: NSColor(white: 0.02, alpha: 1))!
        .draw(in: shape, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Geist im 18er-Raster des Menüleisten-Symbols, (9, 9.4) auf die Mitte
    let u = 40 * k
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: 482 * k + (x - 9) * u, y: 500 * k + (y - 9.4) * u) }
    let left: CGFloat = 4, right: CGFloat = 14, bottom: CGFloat = 3.2, shoulder: CGFloat = 11.3
    let body = NSBezierPath()
    body.move(to: p(left, bottom))
    body.line(to: p(left, shoulder))
    body.appendArc(withCenter: p(9, shoulder), radius: 5 * u, startAngle: 180, endAngle: 0, clockwise: true)
    body.line(to: p(right, bottom))
    let w = (right - left) / 3
    for i in 0..<3 {
        let x0 = right - CGFloat(i) * w
        body.curve(to: p(x0 - w, bottom), controlPoint1: p(x0 - w * 0.2, bottom - 2.2), controlPoint2: p(x0 - w * 0.8, bottom - 2.2))
    }
    body.close()
    NSColor.white.setFill()
    body.fill()

    // Augenbinde: schwarzes Band im Körper, Knoten-Enden weiß nach rechts
    NSGraphicsContext.saveGraphicsState()
    body.addClip()
    NSColor(white: 0.05, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(origin: p(2.6, 9.4), size: NSSize(width: 12.8 * u, height: 2.6 * u))).fill()
    NSGraphicsContext.restoreGraphicsState()
    let tails = NSBezierPath()
    tails.lineWidth = 1.1 * u
    tails.lineCapStyle = .round
    tails.move(to: p(14.4, 10.7)); tails.line(to: p(16.5, 8.1))
    tails.move(to: p(14.4, 10.7)); tails.line(to: p(17.0, 11.7))
    NSColor.white.setStroke()
    tails.stroke()
    // Knoten am Bandende, verbindet Band und Enden
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: p(14.2, 10.7).x - 0.95 * u, y: p(14.2, 10.7).y - 0.95 * u, width: 1.9 * u, height: 1.9 * u)).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: "AppIcon.iconset")
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for (name, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),
                   ("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    try! render(px).write(to: dir.appendingPathComponent("icon_\(name).png"))
}
try! render(1024).write(to: URL(fileURLWithPath: "preview.png"))
