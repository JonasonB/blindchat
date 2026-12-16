import Foundation

/// Findet die lokale Claude-Code-Installation und fragt den Anmeldestatus ab.
/// Die App erbt beim Start aus dem Finder nicht den PATH der Shell, darum
/// fragen wir die Login-Shell des Nutzers und prüfen bekannte Installationsorte.
enum ClaudeCLI {
    struct AuthStatus {
        let loggedIn: Bool
        let method: String
    }

    /// Bekannte Orte, an denen Claude Code installiert wird.
    static var knownLocations: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/.local/bin/claude",          // offizieller Installer (native)
            "\(home)/.claude/local/claude",       // ältere lokale Installation
            "/opt/homebrew/bin/claude",           // Homebrew (Apple Silicon)
            "/usr/local/bin/claude",              // Homebrew (Intel) / npm global
            "\(home)/.npm-global/bin/claude",
            "\(home)/.bun/bin/claude",
            "\(home)/.volta/bin/claude",
        ]
    }

    /// Erweiterter PATH für den Kindprozess (z. B. falls `claude` ein Node-Skript ist).
    static var augmentedPATH: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let current = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var seen = Set<String>()
        return (extra + current).filter { seen.insert($0).inserted }.joined(separator: ":")
    }

    /// Umgebung für Kindprozesse: geerbte CLAUDE*-Variablen (z. B. aus einer laufenden
    /// Claude-Code-Sitzung) entfernen, damit der Chat sauber und unabhängig startet.
    static var cleanEnvironment: [String: String] {
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") }
        env["PATH"] = augmentedPATH
        env["NO_COLOR"] = "1"
        return env
    }

    /// Sucht `claude`: Override aus den Einstellungen, Login-Shell, bekannte Orte.
    /// Bevorzugtes Modell für den Chat (`--model`). Leer = Standard von Claude Code.
    /// Die eigene settings.json wird bewusst nicht geladen, darum wählt man das Modell hier.
    static let modelPresets: [(id: String, name: String)] = [
        ("", tr("Standard", "Default")), ("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku"), ("fable", "Fable"),
    ]
    static var preferredModel: String {
        get { UserDefaults.standard.string(forKey: "claudeModel")?.trimmingCharacters(in: .whitespaces) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "claudeModel") }
    }

    /// Internetzugriff für Claude (Werkzeuge WebSearch und WebFetch). Standard: aus.
    static var webAccess: Bool {
        get { UserDefaults.standard.bool(forKey: "webAccess") }
        set { UserDefaults.standard.set(newValue, forKey: "webAccess") }
    }

    static func locate() -> URL? {
        let fm = FileManager.default
        if let custom = UserDefaults.standard.string(forKey: "claudePathOverride"), !custom.isEmpty,
           fm.isExecutableFile(atPath: custom) {
            return URL(fileURLWithPath: custom)
        }
        if let fromShell = lookupViaLoginShell(), fm.isExecutableFile(atPath: fromShell) {
            return URL(fileURLWithPath: fromShell)
        }
        for path in knownLocations where fm.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    private static func lookupViaLoginShell() -> String? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        // -l lädt das Login-Profil, -i die interaktive rc-Datei (dort setzen viele ihren PATH).
        guard let out = run(URL(fileURLWithPath: shell), ["-l", "-i", "-c", "command -v claude"], timeout: 5) else { return nil }
        // Profile können Text ausgeben; wir nehmen die letzte Zeile, die ein absoluter Pfad ist.
        return out.stdout
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { $0.hasPrefix("/") }
    }

    /// `claude auth status` gibt JSON aus und endet mit Exit-Code 1, wenn niemand angemeldet ist.
    static func authStatus(_ claude: URL) -> AuthStatus? {
        guard let out = run(claude, ["auth", "status"], timeout: 15) else { return nil }
        guard let data = out.stdout.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return AuthStatus(loggedIn: out.status == 0, method: "unbekannt")
        }
        return AuthStatus(loggedIn: (json["loggedIn"] as? Bool) ?? (out.status == 0),
                          method: (json["authMethod"] as? String) ?? "unbekannt")
    }

    static func version(_ claude: URL) -> String? {
        run(claude, ["--version"], timeout: 10)?.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct RunResult { let status: Int32; let stdout: String; let stderr: String }

    /// Führt einen Befehl kurz aus und sammelt die Ausgabe (nur für Status-Abfragen, nie für Chat-Inhalte).
    static func run(_ exe: URL, _ args: [String], timeout: TimeInterval) -> RunResult? {
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        p.environment = cleanEnvironment
        p.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return nil }

        // Ausgabe parallel lesen, damit volle Pipes den Prozess nicht blockieren.
        var outData = Data(), errData = Data()
        let group = DispatchGroup()
        group.enter(); DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter(); DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }

        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning && Date() < deadline { usleep(20_000) }
        if p.isRunning { p.terminate() }
        p.waitUntilExit()
        // Falls ein Enkelprozess die Pipe offen hält, nicht ewig warten.
        if group.wait(timeout: .now() + 2) == .timedOut {
            try? out.fileHandleForReading.close(); try? err.fileHandleForReading.close()
            return RunResult(status: p.terminationStatus, stdout: "", stderr: "")
        }
        return RunResult(status: p.terminationStatus,
                         stdout: String(decoding: outData, as: UTF8.self),
                         stderr: String(decoding: errData, as: UTF8.self))
    }
}
