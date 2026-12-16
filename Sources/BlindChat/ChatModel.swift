import AppKit
import Foundation

/// Ein Anhang (Bild, PDF oder Textdatei), der nur im Arbeitsspeicher liegt.
struct ImageAttachment: Identifiable {
    enum Kind { case image, pdf, text }
    let id = UUID()
    let kind: Kind
    let data: Data            // Bild: PNG/JPEG verkleinert · PDF: Datei · Text: UTF-8
    let mediaType: String     // "image/png", "image/jpeg", "application/pdf", "text/plain"
    let thumbnail: NSImage
    /// Dateiname (bei Bildern aus der Zwischenablage nil).
    var name: String? = nil

    /// PDF-Datei.
    init(pdf: Data, name: String) {
        kind = .pdf; data = pdf; mediaType = "application/pdf"; self.name = name
        thumbnail = NSWorkspace.shared.icon(for: .pdf)
    }

    /// Textdatei (Quelltext, Markdown, CSV, JSON …).
    init(text: String, name: String, icon: NSImage) {
        kind = .text; data = Data(text.utf8); mediaType = "text/plain"; self.name = name
        thumbnail = icon
    }

    /// Verkleinert auf max. 1568 px an der langen Kante (mehr nutzt das Modell nicht)
    /// und wählt PNG oder, falls zu groß, JPEG.
    init?(cgImage: CGImage) {
        let maxEdge: CGFloat = 1568
        let w = CGFloat(cgImage.width), h = CGFloat(cgImage.height)
        let scale = min(1, maxEdge / max(w, h))
        let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())

        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(origin: .zero, size: size))
        guard let scaled = ctx.makeImage() else { return nil }

        let rep = NSBitmapImageRep(cgImage: scaled)
        if let png = rep.representation(using: .png, properties: [:]), png.count < 3_500_000 {
            data = png; mediaType = "image/png"
        } else if let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
            data = jpg; mediaType = "image/jpeg"
        } else { return nil }
        thumbnail = NSImage(cgImage: scaled, size: size)
        kind = .image
    }
}

struct ChatMessage: Identifiable {
    enum Role { case user, assistant, error }
    let id = UUID()
    let role: Role
    var text: String
    var quote: String? = nil
    var images: [ImageAttachment] = []
    var isStreaming = false
    /// Was Claude gerade tut, z. B. „Sucht im Web …“ (nur während des Streamens).
    var activity: String? = nil
}

/// Der gesamte Chat-Zustand. Liegt ausschließlich im Arbeitsspeicher.
@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft = ""
    @Published var pendingQuote: String?
    @Published var pendingImages: [ImageAttachment] = []
    @Published var isBusy = false
    @Published var statusNote: String?
    /// Fenster angeheftet: bleibt offen, wenn man daneben klickt.
    @Published var pinned = false
    /// Gerade wird etwas übers Fenster gezogen (Rahmen anzeigen).
    @Published var dropTargeted = false
    /// App, aus der der Chat geöffnet wurde („Kopieren und zurück“).
    @Published var returnAppName: String?

    /// Anhänge übernehmen (⌘V, Drag & Drop, Menüleisten-Symbol). Probleme als Hinweis zeigen.
    func add(_ result: Attachments.Result) {
        pendingImages += result.attachments
        statusNote = result.problems.isEmpty ? nil : result.problems.joined(separator: " ")
        focusToken += 1
    }
    /// Wird erhöht, wenn das Eingabefeld den Fokus bekommen soll.
    @Published var focusToken = 0

    /// Die letzte eigene Nachricht wird gerade bearbeitet (mit ↑ geholt); Senden ersetzt sie samt Antwort.
    @Published var editingLast = false
    private var session: ClaudeSession?
    private var streamingIndex: Int?
    /// Nächster Text beginnt eine neue Assistenten-Nachricht (nach einer Websuche): Absatz einfügen.
    private var needsBreak = false
    private var gotDeltaThisTurn = false
    /// Falls der Prozess unerwartet endet, schicken wir beim nächsten Mal den Verlauf neu mit.
    private var needsHistoryReplay = false

    var canSend: Bool {
        !isBusy && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingImages.isEmpty || pendingQuote != nil)
    }

    // MARK: - Senden

    // MARK: - Bearbeiten und neu generieren

    /// Index der letzten eigenen Nachricht.
    private var lastUserIndex: Int? { messages.lastIndex { $0.role == .user } }

    var canRegenerate: Bool { !isBusy && lastUserIndex != nil && messages.last?.role != .user }

    /// ↑ im leeren Eingabefeld: letzte eigene Nachricht samt Zitat und Bildern zum Bearbeiten holen.
    @discardableResult
    func recallLast() -> Bool {
        guard !isBusy, draft.isEmpty, pendingQuote == nil, pendingImages.isEmpty,
              let i = lastUserIndex else { return false }
        draft = messages[i].text
        pendingQuote = messages[i].quote
        pendingImages = messages[i].images
        editingLast = true
        focusToken += 1
        return true
    }

    func cancelEdit() {
        editingLast = false
        draft = ""
        pendingQuote = nil
        pendingImages = []
        focusToken += 1
    }

    /// Letzte Frage noch einmal stellen; die alte Antwort wird ersetzt.
    func regenerate() {
        guard canRegenerate, let i = lastUserIndex else { return }
        let m = messages[i]
        draft = m.text.isEmpty ? " " : m.text
        pendingQuote = m.quote
        pendingImages = m.images
        editingLast = true
        send()
    }

    /// Entfernt die letzte Frage samt Antwort. Der laufende Claude-Prozess kennt sie schon,
    /// darum startet er neu und bekommt den gekürzten Verlauf.
    private func rewindLastExchange() {
        guard let i = lastUserIndex else { return }
        messages.removeSubrange(i...)
        session?.stop()
        session = nil
        needsHistoryReplay = messages.contains { $0.role == .user }
    }

    func send() {
        guard canSend else { return }
        guard let claude = ClaudeCLI.locate() else {
            messages.append(ChatMessage(role: .error, text: tr("Claude Code wurde nicht gefunden. Öffne die Einstellungen für die Einrichtung.", "Claude Code was not found. Open Settings to set it up.")))
            return
        }
        if editingLast {
            editingLast = false
            rewindLastExchange()
        }

        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let userMessage = ChatMessage(role: .user, text: text, quote: pendingQuote, images: pendingImages)
        let previous = messages.filter { $0.role != .error }

        draft = ""
        pendingQuote = nil
        pendingImages = []
        statusNote = nil
        messages.append(userMessage)

        do {
            // Modell in den Einstellungen gewechselt: neuen Prozess starten, Verlauf mitschicken.
            if let running = session, running.model != ClaudeCLI.preferredModel || running.webAccess != ClaudeCLI.webAccess {
                running.stop()
                session = nil
                needsHistoryReplay = previous.contains { $0.role == .user }
            }
            if session == nil || session?.isRunning == false {
                session = try ClaudeSession(claude: claude) { [weak self] event in
                    Task { @MainActor in self?.handle(event) }
                }
            }
        } catch {
            messages.append(ChatMessage(role: .error, text: tr("Claude Code ließ sich nicht starten: \(error.localizedDescription)", "Claude Code could not be started: \(error.localizedDescription)")))
            return
        }

        var content: [[String: Any]] = []
        if needsHistoryReplay, !previous.isEmpty {
            content.append(["type": "text", "text": Self.transcript(of: previous)])
            for att in previous.flatMap(\.images) { content.append(Self.attachmentBlock(att)) }
        }
        content += Self.contentBlocks(for: userMessage)
        needsHistoryReplay = false

        messages.append(ChatMessage(role: .assistant, text: "", isStreaming: true))
        streamingIndex = messages.count - 1
        gotDeltaThisTurn = false
        needsBreak = false
        isBusy = true
        session?.send(content: content)
    }

    static func contentBlocks(for m: ChatMessage) -> [[String: Any]] {
        var blocks: [[String: Any]] = []
        if let quote = m.quote, !quote.isEmpty {
            blocks.append(["type": "text", "text": tr("Markierter Text:\n<markierter_text>\n\(quote)\n</markierter_text>", "Selected text:\n<selected_text>\n\(quote)\n</selected_text>")])
        }
        for att in m.images { blocks.append(attachmentBlock(att)) }
        let defaultText: String
        if m.images.isEmpty { defaultText = tr("Bitte erkläre den markierten Text.", "Please explain the selected text.") }
        else if m.images.allSatisfy({ $0.kind == .image }) { defaultText = tr("Was siehst du auf diesem Bild?", "What do you see in this image?") }
        else { defaultText = tr("Bitte sieh dir den Anhang an und fasse ihn kurz zusammen.", "Please look at the attachment and summarize it briefly.") }
        let text = m.text.isEmpty ? defaultText : m.text
        blocks.append(["type": "text", "text": text])
        return blocks
    }

    static func attachmentBlock(_ att: ImageAttachment) -> [String: Any] {
        switch att.kind {
        case .image:
            return ["type": "image", "source": ["type": "base64", "media_type": att.mediaType, "data": att.data.base64EncodedString()]]
        case .pdf:
            return ["type": "document", "title": att.name ?? "Dokument.pdf",
                    "source": ["type": "base64", "media_type": "application/pdf", "data": att.data.base64EncodedString()]]
        case .text:
            let body = String(decoding: att.data, as: UTF8.self)
            let name = att.name ?? "Text"
            return ["type": "text", "text": tr("Datei „\(name)“:\n<datei>\n\(body)\n</datei>", "File “\(name)”:\n<file>\n\(body)\n</file>")]
        }
    }

    /// Bisheriger Verlauf als Text, wenn ein neuer Prozess den Faden aufnehmen muss.
    static func transcript(of messages: [ChatMessage]) -> String {
        var s = tr("Bisheriger Verlauf dieses Chats (zur Fortsetzung):\n", "Previous history of this chat (to continue):\n")
        for m in messages {
            switch m.role {
            case .user:
                s += tr("\n[Nutzer]", "\n[User]")
                if let q = m.quote { s += tr("\nMarkierter Text: \(q)", "\nSelected text: \(q)") }
                if !m.images.isEmpty { s += tr("\n(\(m.images.count) Anhang/Anhänge, unten angehängt)", "\n(\(m.images.count) attachment(s), attached below)") }
                s += "\n\(m.text)\n"
            case .assistant: s += tr("\n[Assistent]\n\(m.text)\n", "\n[Assistant]\n\(m.text)\n")
            case .error: break
            }
        }
        return s + tr("\n--- Ende des Verlaufs. Neue Nachricht folgt. ---", "\n--- End of history. New message follows. ---")
    }

    // MARK: - Ereignisse vom Prozess

    private func handle(_ event: ClaudeSession.Event) {
        switch event {
        case .textDelta(let t):
            gotDeltaThisTurn = true
            if let i = streamingIndex {
                if needsBreak && !messages[i].text.isEmpty && !messages[i].text.hasSuffix("\n") { messages[i].text += "\n\n" }
                needsBreak = false
                messages[i].activity = nil
                messages[i].text += t
            }
        case .messageStart:
            needsBreak = true
        case .toolActivity(let name):
            if let i = streamingIndex {
                messages[i].activity = name.lowercased().contains("fetch") ? tr("Liest eine Webseite …", "Reading a web page …") : tr("Sucht im Web …", "Searching the web …")
            }
        case .assistantText(let t):
            // Nur nutzen, wenn keine Deltas kamen (z. B. ältere CLI-Versionen).
            if !gotDeltaThisTurn, let i = streamingIndex {
                messages[i].text += (messages[i].text.isEmpty ? "" : "\n\n") + t
            }
        case .turnFinished(let isError, let message):
            if let i = streamingIndex {
                messages[i].isStreaming = false
                messages[i].activity = nil
                if isError {
                    messages[i] = ChatMessage(role: .error, text: Self.friendlyError(message ?? tr("Unbekannter Fehler", "Unknown error")))
                } else if messages[i].text.isEmpty, let message {
                    messages[i].text = message
                }
            }
            streamingIndex = nil
            isBusy = false
        case .exited(let status, let stderr):
            if let i = streamingIndex {
                // Prozess ist mitten in der Antwort beendet worden.
                if messages[i].text.isEmpty {
                    messages[i] = ChatMessage(role: .error, text: Self.friendlyError(stderr.isEmpty ? tr("Claude Code wurde beendet (Status \(status)).", "Claude Code exited (status \(status)).") : stderr))
                } else {
                    messages[i].isStreaming = false
                }
                streamingIndex = nil
                isBusy = false
            }
            session = nil
            needsHistoryReplay = messages.contains { $0.role == .user }
        }
    }

    static func friendlyError(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("unrecognized_model") || lower.contains("selected model") || lower.contains("model not found") || lower.contains("invalid model") {
            return tr("Claude Code kennt das gewählte Modell nicht. Wähle in den Einstellungen unter „Modell“ ein anderes.\n\n\(raw.prefix(300))", "Claude Code does not know the selected model. Choose another one in Settings under “Model”.\n\n\(raw.prefix(300))")
        }
        if lower.contains("not logged in") || lower.contains("login") || lower.contains("auth") || lower.contains("401") {
            return tr("Claude Code ist nicht angemeldet. Öffne die Einstellungen und melde dich an.\n\n\(raw.prefix(400))", "Claude Code is not signed in. Open Settings and sign in.\n\n\(raw.prefix(400))")
        }
        return String(raw.prefix(800))
    }

    // MARK: - Steuerung

    func stopGenerating() {
        session?.stop()
        session = nil
        if let i = streamingIndex {
            messages[i].isStreaming = false
            if messages[i].text.isEmpty { messages[i].text = tr("_(abgebrochen)_", "_(stopped)_") }
        }
        streamingIndex = nil
        isBusy = false
        needsHistoryReplay = true
    }

    /// Neuer Chat: Prozess beenden, alles verwerfen.
    func reset() {
        editingLast = false
        session?.stop()
        session = nil
        messages = []
        draft = ""
        pendingQuote = nil
        pendingImages = []
        streamingIndex = nil
        isBusy = false
        needsHistoryReplay = false
        statusNote = nil
    }

    func shutdown() { reset() }
}
