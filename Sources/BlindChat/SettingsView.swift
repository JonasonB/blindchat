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
        panel.title = tr("claude auswählen", "Choose claude")
        panel.message = tr("Wähle die ausführbare Datei von Claude Code (z. B. ~/.local/bin/claude).", "Choose the Claude Code executable (e.g. ~/.local/bin/claude).")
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
            loginLog = tr("Konnte den Login nicht starten: \(error.localizedDescription)", "Could not start the login: \(error.localizedDescription)")
        }
    }

    /// Alternative: den Login im Terminal öffnen (falls der Login ein echtes Terminal verlangt).
    func loginInTerminal() {
        guard let path = claudePath else { return }
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("BlindChat-login-\(UUID().uuidString).command")
        let body = "#!/bin/zsh\n'\(path.replacingOccurrences(of: "'", with: "'\\''"))' auth login\necho\necho '\(tr("Fertig. Du kannst dieses Fenster schließen.", "Done. You can close this window."))'\nrm -f \"$0\"\n"
        do {
            try body.write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            NSWorkspace.shared.open(script)
        } catch {
            loginLog = tr("Konnte das Terminal nicht öffnen: \(error.localizedDescription)", "Could not open Terminal: \(error.localizedDescription)")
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
            Section(tr("Allgemein", "General")) { LoginItemToggle() }
            Section(tr("Modell", "Model")) { ModelPicker() }
            Section("Internet") { WebAccessToggle() }
            Section(tr("Diktat", "Dictation")) { DictationServerToggle() }
            Section(tr("Tastenkürzel", "Shortcuts")) { shortcutSection }
            Section {
                Toggle(tr("Kopierten Text übernehmen", "Use copied text"), isOn: Binding(get: { ClipboardWatcher.isEnabled },
                                                                  set: { ClipboardWatcher.isEnabled = $0; setup.objectWillChange.send() }))
                Note(tr("Text mit ⌘C kopieren und innerhalb von \(Int(ClipboardWatcher.window)) s den Chat öffnen. Für Apps ohne Dienste-Menü, z. B. Claude oder VS Code.", "Copy text with ⌘C and open the chat within \(Int(ClipboardWatcher.window)) s. For apps without a Services menu, e.g. Claude or VS Code."))
                Note(tr("In anderen Apps: Rechtsklick → Dienste → In blindchat fragen. Eigenes Kürzel dafür unter Systemeinstellungen → Tastatur → Tastaturkurzbefehle → Dienste.", "In other apps: right-click → Services → Ask blindchat. Set your own shortcut under System Settings → Keyboard → Keyboard Shortcuts → Services."))
            } header: { Text(tr("Markierter Text", "Selected Text")) }
            Section(tr("Berechtigungen", "Permissions")) {
                PermissionRow(title: tr("Bildschirmaufnahme", "Screen Recording"), detail: tr("Für Bildschirmfotos. Nach dem Erteilen startet blindchat von selbst neu.", "For screenshots. blindchat restarts by itself once granted."),
                              ok: setup.screenOK,
                              request: { ScreenCapture.requestPermission() },
                              settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                PermissionRow(title: tr("Mikrofon & Spracherkennung", "Microphone & Speech Recognition"), detail: tr("Fürs Diktieren.", "For dictation."),
                              ok: setup.dictationOK,
                              request: { Task { _ = await Dictation.requestAccess(); await setup.refresh() } },
                              settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
                Button(tr("Status aktualisieren", "Refresh status")) { Task { await setup.refresh() } }
            }
            if updater.available == nil { Section("Update") { UpdateSection(updater: updater) } }
            Section(tr("Inkognito", "Incognito")) {
                Note(tr("Verlauf und Bilder liegen nur im Arbeitsspeicher. ⌘N oder Beenden verwirft alles. Claude Code läuft ohne Werkzeuge, Sitzungsspeicherung, Hooks, Plugins, MCP-Server und CLAUDE.md.", "History and images live only in memory. ⌘N or quitting discards everything. Claude Code runs without tools, session storage, hooks, plugins, MCP servers and CLAUDE.md."))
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
                Text(setup.customPath == nil ? tr("automatisch", "automatic") : tr("eigener Pfad", "custom path")).foregroundStyle(.secondary)
                Button(tr("Wählen …", "Choose …")) { setup.chooseCustomPath() }
                if setup.customPath != nil { Button(tr("Automatisch", "Automatic")) { setup.resetCustomPath() } }
            }
        }
        if setup.customPathInvalid {
            Label(tr("Der gewählte Pfad ist nicht ausführbar, blindchat sucht automatisch.", "The chosen path is not executable, blindchat searches automatically."), systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.secondary)
        }
        if setup.checking && setup.claudePath == nil {
            HStack { ProgressView().controlSize(.small); Text(tr("Prüfe Installation …", "Checking installation …")).foregroundStyle(.secondary) }
        } else if let path = setup.claudePath {
            LabeledContent(tr("Gefunden", "Found")) {
                VStack(alignment: .trailing) {
                    Text(path).font(.caption.monospaced()).textSelection(.enabled)
                    if let v = setup.claudeVersion { Text(v).font(.caption).foregroundStyle(.secondary) }
                }
            }
            switch setup.loggedIn {
            case .some(true):
                LabeledContent(tr("Anmeldung", "Sign-in")) {
                    Label(setup.authMethod ?? "angemeldet", systemImage: "checkmark").foregroundStyle(.secondary)
                }
            case .some(false):
                LabeledContent(tr("Anmeldung", "Sign-in")) { Label(tr("nicht angemeldet", "not signed in"), systemImage: "xmark").foregroundStyle(.secondary) }
                Note(tr("Der offizielle Login von Claude Code öffnet deinen Browser. blindchat sieht und speichert keine Zugangsdaten.", "The official Claude Code login opens your browser. blindchat never sees or stores credentials."))
                HStack {
                    Button(setup.loginRunning ? tr("Login läuft …", "Signing in …") : tr("Anmelden", "Sign in")) { setup.startLogin() }
                        .disabled(setup.loginRunning)
                    Button(tr("Im Terminal anmelden", "Sign in in Terminal")) { setup.loginInTerminal() }
                    if setup.loginRunning { Button(tr("Abbrechen", "Cancel")) { setup.cancelLogin() } }
                    Spacer()
                    Button(tr("Erneut prüfen", "Check again")) { Task { await setup.refresh() } }
                }
                if !setup.loginLog.isEmpty {
                    ScrollView {
                        Text(setup.loginLog).font(.caption.monospaced()).foregroundStyle(.secondary)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                }
            case .none:
                LabeledContent(tr("Anmeldung", "Sign-in")) {
                    Button(tr("Erneut prüfen", "Check again")) { Task { await setup.refresh() } }
                }
            }
        } else {
            LabeledContent("Status") { Label(tr("nicht installiert", "not installed"), systemImage: "xmark").foregroundStyle(.secondary) }
            Note(tr("Im Terminal installieren, dann hier anmelden:", "Install in Terminal, then sign in here:"))
            CopyableCommand(command: "curl -fsSL https://claude.ai/install.sh | bash")
            HStack {
                Button(tr("Anleitung öffnen", "Open guide")) { NSWorkspace.shared.open(URL(string: "https://code.claude.com/docs/en/setup")!) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Erneut prüfen", "Check again")) { Task { await setup.refresh() } }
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
                    .help(tr("Auf \(action.defaultShortcut.display) zurücksetzen", "Reset to \(action.defaultShortcut.display)"))
                    .opacity(setup.shortcut(for: action) == action.defaultShortcut ? 0 : 1)
                    .disabled(setup.shortcut(for: action) == action.defaultShortcut)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(action.title)
                    if action.isGlobal { Text(tr("systemweit", "system-wide")).font(.caption).foregroundStyle(.secondary) }
                }
            }
            let dups = setup.duplicates(of: action)
            if !dups.isEmpty {
                Label(tr("Gleiches Kürzel wie „\(dups.map(\.title).joined(separator: "“, „"))“.",
                         "Same shortcut as “\(dups.map(\.title).joined(separator: "”, “"))”."), systemImage: "exclamationmark.triangle")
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
        Note(tr("Kürzel anklicken und neue Kombination drücken; nochmal klicken bricht ab. Senden mit ↩︎, neue Zeile mit ⇧↩︎.", "Click a shortcut and press the new combination; click again to cancel. Send with ↩︎, new line with ⇧↩︎."))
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
                Button(tr("Anfragen", "Request")) { request() }
                Button(tr("Öffnen", "Open")) { NSWorkspace.shared.open(URL(string: settingsURL)!) }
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
            LabeledContent(tr("Neu: \(r.version)", "New: \(r.version)")) {
                HStack {
                    Button(tr("Was ist neu?", "What’s new?")) { NSWorkspace.shared.open(r.pageURL) }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                    Button(tr("Jetzt aktualisieren", "Update now")) { Task { await updater.install() } }
                }
            }
            Note(tr("blindchat lädt das Update von GitHub, prüft Signatur und Version, ersetzt sich und startet neu. Der aktuelle Chat geht dabei verloren. Die Bildschirmaufnahme musst du danach eventuell neu erlauben.", "blindchat downloads the update from GitHub, checks signature and version, replaces itself and restarts. The current chat is lost. You may need to allow screen recording again afterwards."))
        case .downloading:
            HStack { ProgressView().controlSize(.small); Text(tr("Lade Update …", "Downloading update …")).foregroundStyle(.secondary) }
        case .installing:
            HStack { ProgressView().controlSize(.small); Text(tr("Installiere und starte neu …", "Installing and restarting …")).foregroundStyle(.secondary) }
        case .checking:
            HStack { ProgressView().controlSize(.small); Text(tr("Suche nach Updates …", "Checking for updates …")).foregroundStyle(.secondary) }
        case .upToDate:
            LabeledContent("Status") {
                HStack { Text("aktuell").foregroundStyle(.secondary); Button(tr("Erneut suchen", "Check again")) { Task { await updater.check() } } }
            }
        case .failed(let msg):
            Label(msg, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
            Button(tr("Erneut suchen", "Check again")) { Task { await updater.check() } }
        case .idle:
            Button(tr("Nach Updates suchen", "Check for updates")) { Task { await updater.check() } }
        }
        Toggle(tr("Automatisch suchen", "Check automatically"), isOn: $auto)
            .onChange(of: auto) { _, on in
                Updater.autoCheck = on
                on ? updater.startAutomaticChecks() : updater.stopAutomaticChecks()
            }
        Note(tr("Fragt beim Start und einmal täglich api.github.com nach dem neuesten Release. Dabei wird nichts aus dem Chat übertragen.", "Asks api.github.com for the latest release at launch and once a day. Nothing from the chat is sent."))
    }
}

/// Wahl des Modells für den Chat (`claude --model`). Gilt ab der nächsten Nachricht.
/// „Beim Anmelden starten“ über SMAppService (kein Hilfsprogramm, keine Berechtigung).
struct LoginItemToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var error: String?

    var body: some View {
        Toggle(tr("Beim Anmelden starten", "Open at login"), isOn: Binding(
            get: { status == .enabled || status == .requiresApproval },
            set: { set($0) }))
        if status == .requiresApproval {
            HStack {
                Label(tr("macOS muss das noch erlauben.", "macOS still needs to allow this."), systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Anmeldeobjekte öffnen", "Open Login Items")) { SMAppService.openSystemSettingsLoginItems() }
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
            self.error = tr("Ging nicht: \(error.localizedDescription)", "Didn’t work: \(error.localizedDescription)")
        }
        status = SMAppService.mainApp.status
    }
}

struct DictationServerToggle: View {
    @State private var on = Dictation.allowServer
    private let offline = Dictation.offlineAvailable
    var body: some View {
        LabeledContent(tr("Offline-Erkennung", "Offline recognition")) {
            Text(offline ? tr("auf diesem Mac verfügbar", "available on this Mac") : tr("auf diesem Mac nicht verfügbar", "not available on this Mac")).foregroundStyle(.secondary)
        }
        if offline {
            Note(tr("Ton und Text bleiben beim Diktieren auf dem Mac.", "Audio and text stay on this Mac while dictating."))
        } else {
            Toggle(tr("Spracherkennung über Apple erlauben", "Allow speech recognition via Apple"), isOn: $on)
                .onChange(of: on) { _, v in Dictation.allowServer = v }
            Note(tr("Dieser Mac kann nicht offline erkennen, oft bei Intel-Macs. Mit diesem Schalter geht der Ton zur Umwandlung an Apple, nicht an Anthropic. Ohne ihn bleibt das Diktat aus.", "This Mac can’t recognize speech offline, common on Intel Macs. With this switch the audio is sent to Apple for transcription, not to Anthropic. Without it, dictation stays off."))
        }
    }
}

struct WebAccessToggle: View {
    @State private var on = ClaudeCLI.webAccess
    var body: some View {
        Toggle(tr("Internetzugriff", "Internet access"), isOn: $on)
            .onChange(of: on) { _, v in ClaudeCLI.webAccess = v }
        Note(tr("Claude darf im Web suchen und Seiten abrufen, wenn eine Frage das braucht, sonst nichts. Suchbegriffe gehen dabei an den Suchdienst von Anthropic, aufgerufene Seiten sehen eine Anfrage. Gilt ab der nächsten Nachricht, der Verlauf bleibt.", "Claude may search the web and fetch pages when a question needs it, nothing else. Search terms go to Anthropic’s search service, fetched pages see a request. Applies from the next message, the history is kept."))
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
        Picker(tr("Verwenden", "Use"), selection: $selection) {
            ForEach(ClaudeCLI.modelPresets, id: \.id) { Text($0.name).tag($0.id) }
            Divider()
            Text(tr("Eigenes …", "Custom …")).tag("custom")
        }
        .onChange(of: selection) { _, new in
            ClaudeCLI.preferredModel = new == "custom" ? custom : new
        }
        if selection == "custom" {
            TextField(tr("Modellname", "Model name"), text: $custom, prompt: Text(tr("z. B. claude-opus-5-5", "e.g. claude-opus-5-5")))
                .onChange(of: custom) { _, new in ClaudeCLI.preferredModel = new }
        }
        Note(tr("Standard ist das Modell, das Claude Code ohne eigene Einstellung nutzt. Ein Wechsel gilt ab der nächsten Nachricht, der Verlauf bleibt. Welche Modelle gehen, hängt von deinem Claude-Konto ab.", "Default is the model Claude Code uses without its own setting. A change applies from the next message, the history is kept. Which models work depends on your Claude account."))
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
            IconButton(symbol: "doc.on.doc", size: 12, help: tr("Kopieren", "Copy")) {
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
        Button(recording ? tr("Kürzel drücken …", "Press shortcut …") : shortcut.display) {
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
