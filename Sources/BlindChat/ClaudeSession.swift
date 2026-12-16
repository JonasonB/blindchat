import Foundation

/// Ein laufender Claude-Code-Prozess für genau einen Chat.
/// Der Prozess bleibt zwischen den Nachrichten offen und hält den Verlauf selbst
/// im Arbeitsspeicher; Nachrichten gehen als stream-json über stdin hinein.
final class ClaudeSession {
    enum Event {
        case textDelta(String)
        /// Vollständiger Text einer Assistenten-Nachricht (Absicherung, falls Deltas fehlen).
        case assistantText(String)
        /// Neue Assistenten-Nachricht im selben Zug (nach einer Websuche).
        case messageStart
        /// Claude benutzt gerade ein Werkzeug (z. B. "web_search", "WebFetch").
        case toolActivity(String)
        case turnFinished(isError: Bool, message: String?)
        case exited(status: Int32, stderr: String)
    }

    static let systemPrompt = """
    Du bist ein hilfreicher Assistent in einem kleinen, schnellen Chat-Fenster auf dem Mac. \
    Antworte knapp und direkt in der Sprache des Nutzers und nutze Markdown, wo es hilft. \
    Du hast keine Werkzeuge und keinen Zugriff auf Dateien, das Internet oder den Rechner. \
    Wenn der Nutzer markierten Text oder Bildschirmfotos mitschickt, beziehe dich darauf.
    """

    static let webSystemPrompt = """
    Du bist ein hilfreicher Assistent in einem kleinen, schnellen Chat-Fenster auf dem Mac. \
    Antworte knapp und direkt in der Sprache des Nutzers und nutze Markdown, wo es hilft. \
    Du kannst im Internet suchen (WebSearch) und Webseiten abrufen (WebFetch). Nutze das, \
    wenn die Frage aktuelle oder nachprüfbare Informationen braucht, und nenne die Quellen als Links. \
    Auf Dateien oder den Rechner hast du keinen Zugriff. \
    Wenn der Nutzer markierten Text oder Bildschirmfotos mitschickt, beziehe dich darauf.
    """

    private let process = Process()
    private let stdin = Pipe()
    private let stdout = Pipe()
    private let stderr = Pipe()
    private let workDir: URL
    private var lineBuffer = Data()
    private var stderrBuffer = Data()
    private let ioQueue = DispatchQueue(label: "BlindChat.ClaudeSession.io")
    private let onEvent: (Event) -> Void
    private(set) var isRunning = false
    /// Nach stop() werden keine Ereignisse mehr gemeldet (verhindert Verwechslung mit einem neuen Prozess).
    private var stopped = false

    private func emit(_ event: Event) {
        DispatchQueue.main.async { if !self.stopped { self.onEvent(event) } }
    }

    /// Modell, mit dem dieser Prozess gestartet wurde ("" = Standard).
    let model: String
    let webAccess: Bool

    init(claude: URL, model: String = ClaudeCLI.preferredModel, webAccess: Bool = ClaudeCLI.webAccess,
         onEvent: @escaping (Event) -> Void) throws {
        self.webAccess = webAccess
        self.onEvent = onEvent
        self.model = model

        // Leerer, privater Arbeitsordner: keine CLAUDE.md, keine Projekteinstellungen.
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlindChat-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])

        process.executableURL = claude
        process.currentDirectoryURL = workDir
        process.arguments = [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--verbose",
            "--include-partial-messages",
            "--no-session-persistence",      // Verlauf nicht auf die Festplatte schreiben
            // Ohne Internet: keine Werkzeuge. Mit: nur Websuche und Seitenabruf, ohne Rückfrage erlaubt.
            "--tools", webAccess ? "WebSearch,WebFetch" : "",
            "--strict-mcp-config",            // keine MCP-Server aus Nutzer-/Projekt-Config
            "--safe-mode",                    // keine Hooks, Plugins, Skills, CLAUDE.md
            "--setting-sources", "",          // keine user/project/local settings.json
            "--disable-slash-commands",
            "--system-prompt", webAccess ? Self.webSystemPrompt : Self.systemPrompt,
        ]
        if webAccess { process.arguments! += ["--allowedTools", "WebSearch,WebFetch"] }
        if !model.isEmpty { process.arguments! += ["--model", model] }

        var env = ClaudeCLI.cleanEnvironment
        // Zusätzliche Absicherung, dass nichts vom Chat auf die Platte wandert.
        env["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] = "1"
        env["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] = "1"
        env["CLAUDE_CODE_DISABLE_FILE_CHECKPOINTING"] = "1"
        env["CLAUDE_CODE_DISABLE_CLAUDE_MDS"] = "1"
        env["DISABLE_TELEMETRY"] = "1"
        env["DISABLE_ERROR_REPORTING"] = "1"
        env["DISABLE_AUTOUPDATER"] = "1"
        process.environment = env

        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            self?.ioQueue.async { self?.consume(data) }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            self?.ioQueue.async {
                guard let self else { return }
                // Nur ein kleiner Puffer für Fehlermeldungen, bleibt im Speicher.
                if self.stderrBuffer.count < 64_000 { self.stderrBuffer.append(data) }
            }
        }
        process.terminationHandler = { [weak self] p in
            guard let self else { return }
            self.ioQueue.async {
                self.isRunning = false
                let err = String(decoding: self.stderrBuffer, as: UTF8.self)
                let status = p.terminationStatus
                self.emit(.exited(status: status, stderr: err))
                self.cleanupWorkDir()
            }
        }

        do {
            try process.run()
            isRunning = true
        } catch {
            cleanupWorkDir()
            throw error
        }
    }

    /// Schickt eine Nutzernachricht (Text- und Bild-Blöcke im Format der Messages-API).
    func send(content: [[String: Any]]) {
        let message: [String: Any] = [
            "type": "user",
            "message": ["role": "user", "content": content],
            "parent_tool_use_id": NSNull(),
        ]
        guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(0x0A)
        try? stdin.fileHandleForWriting.write(contentsOf: data)
    }

    func stop() {
        stopped = true
        shutdownProcess()
    }

    deinit {
        // Kein self in asynchronen Blöcken festhalten – nur synchron aufräumen.
        shutdownProcess()
    }

    private func shutdownProcess() {
        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil
        process.terminationHandler = nil
        try? stdin.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
        try? FileManager.default.removeItem(at: workDir)
    }

    private func cleanupWorkDir() {
        try? FileManager.default.removeItem(at: workDir)
    }

    // MARK: - Ausgabe parsen (eine JSON-Zeile pro Ereignis)

    private func consume(_ data: Data) {
        guard !data.isEmpty else { return }
        lineBuffer.append(data)
        while let nl = lineBuffer.firstIndex(of: 0x0A) {
            let line = lineBuffer[lineBuffer.startIndex..<nl]
            lineBuffer.removeSubrange(lineBuffer.startIndex...nl)
            if !line.isEmpty { handle(line: Data(line)) }
        }
    }

    private func handle(line: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = obj["type"] as? String else { return }
        var event: Event?
        switch type {
        case "stream_event":
            if let ev = obj["event"] as? [String: Any], ev["type"] as? String == "message_start" {
                event = .messageStart
            } else if let ev = obj["event"] as? [String: Any], ev["type"] as? String == "content_block_start",
                      let block = ev["content_block"] as? [String: Any],
                      ["tool_use", "server_tool_use"].contains(block["type"] as? String ?? ""),
                      let name = block["name"] as? String {
                event = .toolActivity(name)
            } else if let ev = obj["event"] as? [String: Any],
               ev["type"] as? String == "content_block_delta",
               let delta = ev["delta"] as? [String: Any],
               delta["type"] as? String == "text_delta",
               let text = delta["text"] as? String {
                event = .textDelta(text)
            }
        case "assistant":
            if let msg = obj["message"] as? [String: Any],
               let blocks = msg["content"] as? [[String: Any]] {
                let text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
                if !text.isEmpty { event = .assistantText(text) }
            }
        case "result":
            let isError = (obj["is_error"] as? Bool) ?? ((obj["subtype"] as? String) != "success")
            event = .turnFinished(isError: isError, message: obj["result"] as? String)
        default:
            break
        }
        if let event { emit(event) }
    }
}
