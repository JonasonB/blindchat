import AppKit
import UniformTypeIdentifiers

/// Macht aus Dateien, Zwischenablage oder hineingezogenen Inhalten Anhänge.
/// Alles bleibt im Arbeitsspeicher; die Originaldateien werden nur gelesen.
enum Attachments {
    static let maxPDFBytes = 20_000_000
    static let maxTextBytes = 300_000

    struct Result {
        var attachments: [ImageAttachment] = []
        var problems: [String] = []
    }

    /// Dateien (aus Finder, Drag & Drop oder Zwischenablage).
    static func from(urls: [URL]) -> Result {
        var r = Result()
        for url in urls where url.isFileURL {
            let name = url.lastPathComponent
            let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
                ?? UTType(filenameExtension: url.pathExtension) ?? .data
            if type.conforms(to: .directory) {
                r.problems.append("„\(name)“ ist ein Ordner.")
            } else if type.conforms(to: .pdf) {
                guard let data = try? Data(contentsOf: url) else { r.problems.append("„\(name)“ ließ sich nicht lesen."); continue }
                guard data.count <= maxPDFBytes else { r.problems.append("„\(name)“ ist größer als 20 MB."); continue }
                r.attachments.append(ImageAttachment(pdf: data, name: name))
            } else if type.conforms(to: .image) {
                guard let img = NSImage(contentsOf: url), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      var att = ImageAttachment(cgImage: cg) else { r.problems.append("„\(name)“ ließ sich nicht als Bild lesen."); continue }
                att.name = name
                r.attachments.append(att)
            } else if let text = readText(url) {
                guard text.utf8.count <= maxTextBytes else { r.problems.append("„\(name)“ ist zu lang (max. 300 KB Text)."); continue }
                r.attachments.append(ImageAttachment(text: text, name: name, icon: NSWorkspace.shared.icon(forFile: url.path)))
            } else {
                r.problems.append("„\(name)“: Nur Bilder, PDFs und Textdateien lassen sich anhängen.")
            }
        }
        return r
    }

    /// Liest Textdateien (auch Quelltext ohne bekannten Typ), solange sie gültiges UTF-8 sind.
    private static func readText(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count <= maxTextBytes * 4 else { return nil }
        if data.prefix(8000).contains(0) { return nil }      // Binärdatei
        return String(data: data, encoding: .utf8)
    }

    /// Inhalt einer Zwischenablage oder eines Drags. `nil`, wenn nichts Passendes darin ist
    /// (dann soll z. B. das Textfeld normal einfügen).
    static func from(pasteboard pb: NSPasteboard, allowPlainTextFallback: Bool = false) -> Result? {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return from(urls: urls)
        }
        // Text hat Vorrang vor Bildern (viele Apps legen beim Kopieren von Text zusätzlich ein Bild ab).
        if !allowPlainTextFallback, pb.string(forType: .string) != nil { return nil }
        if let img = NSImage(pasteboard: pb), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let att = ImageAttachment(cgImage: cg) {
            return Result(attachments: [att])
        }
        return nil
    }

    static let dragTypes: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff]
}
