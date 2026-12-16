import SwiftUI
import ServiceManagement
import AppKit

/// Zustand für Einrichtung und Einstellungen.
@MainActor
final class SetupState: ObservableObject {
    @Published var claudePath: String?
    @Published var claudeVersion: String?
    @Published var loggedIn: Bool?
    @Published var authMethod: String?
    @Published var checking = false
    @Published var loginLog = ""
    @Published var loginRunning = false

    @Published var screenOK = ScreenCapture.hasPermission
    @Published var dictationOK = Dictation.micAllowed && Dictation.speechAllowed
    /// Selbst gewählter Pfad zu `claude`; leer = automatisch suchen.
    @Published var customPath: String? = UserDefaults.standard.string(forKey: "claudePathOverride")

    @Published var shortcut: Shortcut
    @Published var shortcutError: String?
    @Published var shortcutWarnings: [String] = []
    /// Kürzel im geöffneten Chat (alles außer „Chat öffnen“, das ist `shortcut`).
    @Published private(set) var localShortcuts: [ShortcutAction: Shortcut] = [:]

    var onShortcutChange: ((Shortcut) -> Void)?
    private var loginProcess: Process?

    var isReady: Bool { claudePath != nil && loggedIn == true }

    init() {
        if let data = UserDefaults.standard.data(forKey: "shortcut"),
           let s = try? JSONDecoder().decode(Shortcut.self, from: data) {
            shortcut = s
        } else {
            shortcut = .default
        }
        if let data = UserDefaults.standard.data(forKey: "localShortcuts"),
           let stored = try? JSONDecoder().decode([String: Shortcut].self, from: data) {
            for (k, v) in stored { if let a = ShortcutAction(rawValue: k) { localShortcuts[a] = v } }
        }
    }

    func shortcut(for action: ShortcutAction) -> Shortcut {
        action.isGlobal ? shortcut : (localShortcuts[action] ?? action.defaultShortcut)
    }

    func setShortcut(_ s: Shortcut, for action: ShortcutAction) {
        if action.isGlobal { setShortcut(s); return }
        localShortcuts[action] = s == action.defaultShortcut ? nil : s
        let raw = Dictionary(uniqueKeysWithValues: localShortcuts.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(raw) { UserDefaults.standard.set(data, forKey: "localShortcuts") }
    }

    /// Aktion, die im Chat zu diesem Tastendruck gehört.
    func localAction(for s: Shortcut) -> ShortcutAction? {
        ShortcutAction.allCases.first { !$0.isGlobal && shortcut(for: $0) == s }
    }

    /// Andere Aktionen mit demselben Kürzel.
    func duplicates(of action: ShortcutAction) -> [ShortcutAction] {
        let s = shortcut(for: action)
        return ShortcutAction.allCases.filter { $0 != action && shortcut(for: $0) == s }
    }

    func refresh() async {
        checking = true
        screenOK = ScreenCapture.hasPermission
        dictationOK = Dictation.micAllowed && Dictation.speechAllowed
        let result = await Task.detached { () -> (String?, String?, ClaudeCLI.AuthStatus?) in
            guard let url = ClaudeCLI.locate() else { return (nil, nil, nil) }
            return (url.path, ClaudeCLI.version(url), ClaudeCLI.authStatus(url))
        }.value
        claudePath = result.0
        claudeVersion = result.1
        loggedIn = result.2?.loggedIn
        authMethod = result.2?.method
        checking = false
    }

    /// Eigene Claude-Code-Installation wählen (z. B. an einem ungewöhnlichen Ort).
    func chooseCustomPath() {
        let panel = NSOpenPanel()
        panel.title = "claude auswählen"
        panel.message = "Wähle die ausführbare Datei von Claude Code (z. B. ~/.local/bin/claude)."
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.treatsFilePackagesAsDirectories = true
        panel.directoryURL = URL(fileURLWithPath: claudePath.map { ($0 as NSString).deletingLastPathComponent } ?? NSHomeDirectory())
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.path
        UserDefaults.standard.set(path, forKey: "claudePathOverride")
        customPath = path
        Task { await refresh() }
    }

    func resetCustomPath() {
        UserDefaults.standard.removeObject(forKey: "claudePathOverride")
        customPath = nil
        Task { await refresh() }
    }

    /// Gewählter Pfad existiert nicht (mehr) oder ist nicht ausführbar.
    var customPathInvalid: Bool {
        guard let c = customPath, !c.isEmpty else { return false }
        return !FileManager.default.isExecutableFile(atPath: c)
    }

    func setShortcut(_ s: Shortcut) {
        shortcut = s
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: "shortcut") }
        onShortcutChange?(s)
    }

    /// Startet den offiziellen Login von Claude Code (`claude auth login`). Er öffnet den Browser;
    /// die App selbst sieht und speichert dabei keine Zugangsdaten.
    func startLogin() {
        guard let path = claudePath, !loginRunning else { return }
        loginLog = ""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["auth", "login"]
        p.environment = ClaudeCLI.cleanEnvironment
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let s = String(decoding: h.availableData, as: UTF8.self)
            guard !s.isEmpty else { return }
            Task { @MainActor in self?.loginLog += s }
        }
        p.terminationHandler = { [weak self] _ in
            pipe.fileHandleForReading.readabilityHandler = nil
            Task { @MainActor in
                self?.loginRunning = false
                await self?.refresh()
            }
        }
        do {
            try p.run()
            loginProcess = p
            loginRunning = true
        } catch {
            loginLog = "Konnte den Login nicht starten: \(error.localizedDescription)"
        }
    }

    /// Alternative: den Login im Terminal öffnen (falls der Login ein echtes Terminal verlangt).
    func loginInTerminal() {
        guard let path = claudePath else { return }
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("BlindChat-login-\(UUID().uuidString).command")
        let body = "#!/bin/zsh\n'\(path.replacingOccurrences(of: "'", with: "'\\''"))' auth login\necho\necho 'Fertig. Du kannst dieses Fenster schließen.'\nrm -f \"$0\"\n"
        do {
            try body.write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            NSWorkspace.shared.open(script)
        } catch {
            loginLog = "Konnte das Terminal nicht öffnen: \(error.localizedDescription)"
        }
    }

    func cancelLogin() { loginProcess?.terminate() }
}

struct SettingsView: View {
    @ObservedObject var setup: SetupState
    @ObservedObject var updater: Updater

    var body: some View {
        Form {
            if updater.available != nil { Section("Update") { UpdateSection(updater: updater) } }
            Section("Claude Code") { claudeSection }
            Section("Allgemein") { LoginItemToggle() }
            Section("Modell") { ModelPicker() }
            Section("Internet") { WebAccessToggle() }
            Section("Diktat") { DictationServerToggle() }
            Section("Tastenkürzel") { shortcutSection }
            Section {
                Toggle("Kopierten Text übernehmen", isOn: Binding(get: { ClipboardWatcher.isEnabled },
                                                                  set: { ClipboardWatcher.isEnabled = $0; setup.objectWillChange.send() }))
                Note("Text mit ⌘C kopieren und innerhalb von \(Int(ClipboardWatcher.window)) s den Chat öffnen. Für Apps ohne Dienste-Menü, z. B. Claude oder VS Code.")
                Note("In anderen Apps: Rechtsklick → Dienste → In blindchat fragen. Eigenes Kürzel dafür unter Systemeinstellungen → Tastatur → Tastaturkurzbefehle → Dienste.")
            } header: { Text("Markierter Text") }
            Section("Berechtigungen") {
                PermissionRow(title: "Bildschirmaufnahme", detail: "Für Bildschirmfotos. Nach dem Erteilen startet blindchat von selbst neu.",
                              ok: setup.screenOK,
                              request: { ScreenCapture.requestPermission() },
                              settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                PermissionRow(title: "Mikrofon & Spracherkennung", detail: "Fürs Diktieren.",
                              ok: setup.dictationOK,
                              request: { Task { _ = await Dictation.requestAccess(); await setup.refresh() } },
                              settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
                Button("Status aktualisieren") { Task { await setup.refresh() } }
            }
            if updater.available == nil { Section("Update") { UpdateSection(updater: updater) } }
            Section("Inkognito") {
                Note("Verlauf und Bilder liegen nur im Arbeitsspeicher. ⌘N oder Beenden verwirft alles. Claude Code läuft ohne Werkzeuge, Sitzungsspeicherung, Hooks, Plugins, MCP-Server und CLAUDE.md.")
            }
        }
        .formStyle(.grouped)
        .tint(.primary)
        .frame(minWidth: 420, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
        .task { await setup.refresh() }
    }

    @ViewBuilder private var claudeSection: some View {
        LabeledContent("Installation") {
            HStack {
                Text(setup.customPath == nil ? "automatisch" : "eigener Pfad").foregroundStyle(.secondary)
                Button("Wählen …") { setup.chooseCustomPath() }
                if setup.customPath != nil { Button("Automatisch") { setup.resetCustomPath() } }
            }
        }
        if setup.customPathInvalid {
            Label("Der gewählte Pfad ist nicht ausführbar, blindchat sucht automatisch.", systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.secondary)
        }
        if setup.checking && setup.claudePath == nil {
            HStack { ProgressView().controlSize(.small); Text("Prüfe Installation …").foregroundStyle(.secondary) }
        } else if let path = setup.claudePath {
            LabeledContent("Gefunden") {
                VStack(alignment: .trailing) {
                    Text(path).font(.caption.monospaced()).textSelection(.enabled)
                    if let v = setup.claudeVersion { Text(v).font(.caption).foregroundStyle(.secondary) }
                }
            }
            switch setup.loggedIn {
            case .some(true):
                LabeledContent("Anmeldung") {
                    Label(setup.authMethod ?? "angemeldet", systemImage: "checkmark").foregroundStyle(.secondary)
                }
            case .some(false):
                LabeledContent("Anmeldung") { Label("nicht angemeldet", systemImage: "xmark").foregroundStyle(.secondary) }
                Note("Der offizielle Login von Claude Code öffnet deinen Browser. blindchat sieht und speichert keine Zugangsdaten.")
                HStack {
                    Button(setup.loginRunning ? "Login läuft …" : "Anmelden") { setup.startLogin() }
                        .disabled(setup.loginRunning)
                    Button("Im Terminal anmelden") { setup.loginInTerminal() }
                    if setup.loginRunning { Button("Abbrechen") { setup.cancelLogin() } }
                    Spacer()
                    Button("Erneut prüfen") { Task { await setup.refresh() } }
                }
                if !setup.loginLog.isEmpty {
                    ScrollView {
                        Text(setup.loginLog).font(.caption.monospaced()).foregroundStyle(.secondary)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                }
            case .none:
                LabeledContent("Anmeldung") {
                    Button("Erneut prüfen") { Task { await setup.refresh() } }
                }
            }
        } else {
            LabeledContent("Status") { Label("nicht installiert", systemImage: "xmark").foregroundStyle(.secondary) }
            Note("Im Terminal installieren, dann hier anmelden:")
            CopyableCommand(command: "curl -fsSL https://claude.ai/install.sh | bash")
            HStack {
                Button("Anleitung öffnen") { NSWorkspace.shared.open(URL(string: "https://code.claude.com/docs/en/setup")!) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                Spacer()
                Button("Erneut prüfen") { Task { await setup.refresh() } }
            }
        }
    }

    @ViewBuilder private var shortcutSection: some View {
        ForEach(ShortcutAction.allCases) { action in
            LabeledContent {
                HStack(spacing: 6) {
                    ShortcutRecorder(shortcut: setup.shortcut(for: action)) { setup.setShortcut($0, for: action) }
                    Button { setup.setShortcut(action.defaultShortcut, for: action) } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help("Auf \(action.defaultShortcut.display) zurücksetzen")
                    .opacity(setup.shortcut(for: action) == action.defaultShortcut ? 0 : 1)
                    .disabled(setup.shortcut(for: action) == action.defaultShortcut)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(action.title)
                    if action.isGlobal { Text("systemweit").font(.caption).foregroundStyle(.secondary) }
                }
            }
            let dups = setup.duplicates(of: action)
            if !dups.isEmpty {
                Label("Gleiches Kürzel wie „\(dups.map(\.title).joined(separator: "“, „"))“.", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if action.isGlobal {
                if let err = setup.shortcutError {
                    Label(err, systemImage: "exclamationmark.triangle").font(.callout)
                }
                ForEach(setup.shortcutWarnings, id: \.self) { w in
                    Label(w, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        Note("Kürzel anklicken und neue Kombination drücken; nochmal klicken bricht ab. Senden mit ↩︎, neue Zeile mit ⇧↩︎.")
    }
}

struct PermissionRow: View {
    let title: String
    let detail: String
    let ok: Bool
    let request: () -> Void
    let settingsURL: String

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: ok ? "checkmark" : "circle.dashed").foregroundStyle(.secondary).frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !ok {
                Button("Anfragen") { request() }
                Button("Öffnen") { NSWorkspace.shared.open(URL(string: settingsURL)!) }
            }
        }
    }
}

/// Version, Update-Suche und Installation.
struct UpdateSection: View {
    @ObservedObject var updater: Updater
    @State private var auto = Updater.autoCheck

    var body: some View {
        LabeledContent("Version") { Text(updater.currentVersion).foregroundStyle(.secondary) }
        switch updater.state {
        case .available(let r):
            LabeledContent("Neu: \(r.version)") {
                HStack {
                    Button("Was ist neu?") { NSWorkspace.shared.open(r.pageURL) }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                    Button("Jetzt aktualisieren") { Task { await updater.install() } }
                }
            }
            Note("blindchat lädt das Update von GitHub, prüft Signatur und Version, ersetzt sich und startet neu. Der aktuelle Chat geht dabei verloren. Die Bildschirmaufnahme musst du danach eventuell neu erlauben.")
        case .downloading:
            HStack { ProgressView().controlSize(.small); Text("Lade Update …").foregroundStyle(.secondary) }
        case .installing:
            HStack { ProgressView().controlSize(.small); Text("Installiere und starte neu …").foregroundStyle(.secondary) }
        case .checking:
            HStack { ProgressView().controlSize(.small); Text("Suche nach Updates …").foregroundStyle(.secondary) }
        case .upToDate:
            LabeledContent("Status") {
                HStack { Text("aktuell").foregroundStyle(.secondary); Button("Erneut suchen") { Task { await updater.check() } } }
            }
        case .failed(let msg):
            Label(msg, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
            Button("Erneut suchen") { Task { await updater.check() } }
        case .idle:
            Button("Nach Updates suchen") { Task { await updater.check() } }
        }
        Toggle("Automatisch suchen", isOn: $auto)
            .onChange(of: auto) { _, on in
                Updater.autoCheck = on
                on ? updater.startAutomaticChecks() : updater.stopAutomaticChecks()
            }
        Note("Fragt beim Start und einmal täglich api.github.com nach dem neuesten Release. Dabei wird nichts aus dem Chat übertragen.")
    }
}

/// Wahl des Modells für den Chat (`claude --model`). Gilt ab der nächsten Nachricht.
/// „Beim Anmelden starten“ über SMAppService (kein Hilfsprogramm, keine Berechtigung).
struct LoginItemToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var error: String?

    var body: some View {
        Toggle("Beim Anmelden starten", isOn: Binding(
            get: { status == .enabled || status == .requiresApproval },
            set: { set($0) }))
        if status == .requiresApproval {
            HStack {
                Label("macOS muss das noch erlauben.", systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Anmeldeobjekte öffnen") { SMAppService.openSystemSettingsLoginItems() }
            }
        }
        if let error {
            Label(error, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func set(_ on: Bool) {
        error = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            self.error = "Ging nicht: \(error.localizedDescription)"
        }
        status = SMAppService.mainApp.status
    }
}

struct DictationServerToggle: View {
    @State private var on = Dictation.allowServer
    private let offline = Dictation.offlineAvailable
    var body: some View {
        LabeledContent("Offline-Erkennung") {
            Text(offline ? "auf diesem Mac verfügbar" : "auf diesem Mac nicht verfügbar").foregroundStyle(.secondary)
        }
        if offline {
            Note("Ton und Text bleiben beim Diktieren auf dem Mac.")
        } else {
            Toggle("Spracherkennung über Apple erlauben", isOn: $on)
                .onChange(of: on) { _, v in Dictation.allowServer = v }
            Note("Dieser Mac kann nicht offline erkennen, oft bei Intel-Macs. Mit diesem Schalter geht der Ton zur Umwandlung an Apple, nicht an Anthropic. Ohne ihn bleibt das Diktat aus.")
        }
    }
}

struct WebAccessToggle: View {
    @State private var on = ClaudeCLI.webAccess
    var body: some View {
        Toggle("Internetzugriff", isOn: $on)
            .onChange(of: on) { _, v in ClaudeCLI.webAccess = v }
        Note("Claude darf im Web suchen und Seiten abrufen, wenn eine Frage das braucht, sonst nichts. Suchbegriffe gehen dabei an den Suchdienst von Anthropic, aufgerufene Seiten sehen eine Anfrage. Gilt ab der nächsten Nachricht, der Verlauf bleibt.")
    }
}

struct ModelPicker: View {
    @State private var selection: String
    @State private var custom: String

    init() {
        let current = ClaudeCLI.preferredModel
        let isPreset = ClaudeCLI.modelPresets.contains { $0.id == current }
        _selection = State(initialValue: isPreset ? current : "custom")
        _custom = State(initialValue: isPreset ? "" : current)
    }

    var body: some View {
        Picker("Verwenden", selection: $selection) {
            ForEach(ClaudeCLI.modelPresets, id: \.id) { Text($0.name).tag($0.id) }
            Divider()
            Text("Eigenes …").tag("custom")
        }
        .onChange(of: selection) { _, new in
            ClaudeCLI.preferredModel = new == "custom" ? custom : new
        }
        if selection == "custom" {
            TextField("Modellname", text: $custom, prompt: Text("z. B. claude-opus-5-5"))
                .onChange(of: custom) { _, new in ClaudeCLI.preferredModel = new }
        }
        Note("Standard ist das Modell, das Claude Code ohne eigene Einstellung nutzt. Ein Wechsel gilt ab der nächsten Nachricht, der Verlauf bleibt. Welche Modelle gehen, hängt von deinem Claude-Konto ab.")
    }
}

/// Dezenter Hinweis, einfarbig.
struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct CopyableCommand: View {
    let command: String
    var body: some View {
        HStack {
            Text(command).font(.caption.monospaced()).textSelection(.enabled)
            Spacer()
            IconButton(symbol: "doc.on.doc", size: 12, help: "Kopieren") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
    }
}

/// Klick → nächste Tastenkombination wird aufgenommen. Esc bricht ab.
struct ShortcutRecorder: View {
    let shortcut: Shortcut
    let onChange: (Shortcut) -> Void
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(recording ? "Kürzel drücken …" : shortcut.display) {
            recording ? stop() : start()
        }
        .frame(minWidth: 150)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        NotificationCenter.default.post(name: .shortcutRecordingChanged, object: true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !mods.isEmpty || Shortcut.allowedWithoutModifier(UInt32(event.keyCode)) else { NSSound.beep(); return nil }
            onChange(Shortcut(event: event))
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { NotificationCenter.default.post(name: .shortcutRecordingChanged, object: false) }
        recording = false
    }
}

extension Notification.Name {
    static let shortcutRecordingChanged = Notification.Name("BlindChat.shortcutRecordingChanged")
}
