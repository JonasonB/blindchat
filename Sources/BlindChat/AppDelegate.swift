import AppKit
import ServiceManagement
import SwiftUI
import Combine

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        // Schreiben in die Pipe eines beendeten Claude-Prozesses darf die App nicht beenden.
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // kein Dock-Icon
        app.run()
    }

    private let model = ChatModel()
    private let setup = SetupState()
    private let hotKeys = HotKeyManager()
    private let regionSelector = RegionSelector()
    private let clipboard = ClipboardWatcher()
    private let updater = Updater()
    private let dictation = Dictation()
    /// Text im Eingabefeld beim Start des Diktats; Erkanntes wird angehängt.
    private var dictationBase = ""
    private var dictationObserver: AnyCancellable?
    private var busyObserver: AnyCancellable?
    private var resetObserver: AnyCancellable?
    /// Antwort kam, während der Chat zu war: Haken im Symbol, bis der Chat geöffnet wird.
    private var unseenAnswer = false
    private let liveActivity = LiveActivityController()
    private var statusItem: NSStatusItem!
    private var panel: ChatPanel!
    private var settingsWindow: NSWindow?
    private var capturing = false
    /// Bereichsauswahl läuft, der Chat ist dafür versteckt.
    private var selectingRegion = false { didSet { updateStatusIcon() } }
    /// Zeitpunkt, an dem das Fenster durch einen Klick daneben geschlossen wurde.
    private var lastAutoHide = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        removeLeftoverTempDirs()
        setupStatusItem()
        setupPanel()
        setupMainMenu()
        NSApp.servicesProvider = self
        liveActivity.cleanUpPreviousRun()
        busyObserver = model.$isBusy.removeDuplicates().dropFirst().sink { [weak self] busy in
            MainActor.assumeIsolated { self?.busyChanged(busy) }
        }
        // Neuer Chat (egal über welchen Weg): Haken entfernen.
        resetObserver = model.$messages.map(\.isEmpty).removeDuplicates().filter { $0 }.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.unseenAnswer = false; self?.updateStatusIcon() }
        }
        NSUpdateDynamicServices()

        setup.onShortcutChange = { [weak self] s in self?.registerHotKey(s) }
        registerHotKey(setup.shortcut)
        updater.startAutomaticChecks()
        dictation.onText = { [weak self] text in
            guard let self, self.dictation.isRecording else { return }
            self.model.draft = self.dictationBase + text
        }
        // Beim Senden Diktat beenden.
        dictationObserver = model.$isBusy.filter { $0 }.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.dictation.stop() }
        }
        NotificationCenter.default.addObserver(forName: .shortcutRecordingChanged, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Während der Aufnahme das alte Kürzel freigeben, damit es aufgenommen werden kann.
                if note.object as? Bool == true { self.hotKeys.unregister() } else { self.registerHotKey(self.setup.shortcut) }
            }
        }

        #if DEBUG
        installDebugHook()
        #endif

        // Erster Start: Installation und Anmeldung prüfen, bei Bedarf Anleitung zeigen.
        Task {
            await setup.refresh()
            if !setup.isReady { showSettings() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        liveActivity.endAll()
        model.shutdown()
    }

    // MARK: - Menüleiste

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = GhostIcon.make()
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.addItem(withTitle: "Chat öffnen", action: #selector(openChatFromMenu), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Neuer Chat", action: #selector(newChat), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Einstellungen …", action: #selector(showSettings), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "BlindChat beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            if Date().timeIntervalSince(lastAutoHide) < 0.4 { return }
            togglePanel()
        }
    }

    @objc private func openChatFromMenu() { showPanel() }
    @objc private func newChat() { model.reset(); showPanel() }

    /// Hauptmenü, damit ⌘Q, ⌘C/⌘V/⌘A usw. in Textfeldern funktionieren.
    private func setupMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Einstellungen …", action: #selector(showSettings), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "BlindChat beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Bearbeiten")
        edit.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Wiederholen", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    // MARK: - Chatfenster

    private func setupPanel() {
        let view = ChatView(model: model,
                            updater: updater,
                            dictation: dictation,
                            onDictate: { [weak self] in self?.toggleDictation() },
                            onSettings: { [weak self] in self?.showSettings() })
        let hosting = NSHostingView(rootView: view)
        panel = ChatPanel(content: hosting)
        // Klick neben das Fenster (anderes Fenster/andere App wird aktiv) schließt den Chat.
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible, !self.capturing else { return }
                self.lastAutoHide = Date()
                self.dictation.stop()
                self.panel.orderOut(nil)
                self.updateStatusIcon()
            }
        }
        // Alle Kürzel im Chat kommen aus den Einstellungen.
        panel.onKey = { [weak self] event in
            guard let self else { return false }
            // ↑ im leeren Eingabefeld holt die letzte eigene Nachricht zum Bearbeiten.
            if event.keyCode == 126, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
               model.recallLast() { return true }
            guard let action = setup.localAction(for: Shortcut(event: event)) else { return false }
            perform(action)
            return true
        }
    }

    private func perform(_ action: ShortcutAction) {
        switch action {
        case .openChat: togglePanel()
        case .newChat: dictation.stop(); model.reset(); model.focusToken += 1
        case .dictate: toggleDictation()
        case .captureScreen: captureFullScreen()
        case .captureRegion: captureRegion()
        case .closeChat: hidePanel()
        case .settings: showSettings()
        }
    }

    private func toggleDictation() {
        if !dictation.isRecording {
            let d = model.draft
            dictationBase = d.isEmpty || d.hasSuffix(" ") || d.hasSuffix("\n") ? d : d + " "
            model.statusNote = nil
            Task {
                await dictation.start()
                if let err = dictation.error { model.statusNote = err }
            }
        } else {
            dictation.stop()
        }
        model.focusToken += 1
    }

    private func registerHotKey(_ s: Shortcut) {
        setup.shortcutWarnings = ShortcutConflicts.check(s)
        do {
            try hotKeys.register(s) { [weak self] in self?.togglePanel() }
            setup.shortcutError = nil
        } catch HotKeyManager.RegistrationError.alreadyTaken {
            setup.shortcutError = "\(s.display) ist von einer anderen App belegt."
        } catch {
            setup.shortcutError = "\(s.display) konnte nicht registriert werden (\(error))."
        }
    }

    private func togglePanel() {
        if panel.isVisible && panel.isKeyWindow { hidePanel(); return }
        // Gerade eben mit ⌘C Kopiertes als Zitat anbieten (für Apps ohne Dienste-Menü).
        if let text = clipboard.freshText() { model.pendingQuote = text }
        showPanel()
    }

    // MARK: - Dienst „In BlindChat fragen“

    /// Wird von macOS über das Dienste-Menü aufgerufen (Rechtsklick auf markierten Text → Dienste).
    /// Die quellende App übergibt den Text selbst; dafür braucht BlindChat keine Berechtigung.
    @objc func askBlindChat(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error.pointee = "Kein Text markiert." as NSString
            return
        }
        model.pendingQuote = text
        showPanel()
    }

    // MARK: - Live Activity

    /// Punkte, solange Claude antwortet oder ein Bereich gewählt wird; Haken, wenn die Antwort
    /// bei geschlossenem Chat ankommt, bis der Chat wieder geöffnet wird.
    /// macOS startet Live Activities nur aus dem Vordergrund – deshalb beginnt sie schon beim
    /// Senden (die App ist dann vorne) und nicht erst beim Rausklicken.
    private enum ActivityState: Equatable { case none, working, done }

    private var activityState: ActivityState {
        if model.isBusy || selectingRegion { return .working }
        return unseenAnswer && !panel.isVisible ? .done : .none
    }

    private func busyChanged(_ busy: Bool) {
        if !busy && !panel.isVisible && model.messages.last?.role != nil { unseenAnswer = true }
        // @Published meldet vor dem Setzen – erst danach auswerten.
        DispatchQueue.main.async { [weak self] in self?.updateStatusIcon() }
    }

    private func updateStatusIcon() {
        guard panel != nil else { return }
        switch activityState {
        case .none: liveActivity.end()
        case .working: liveActivity.show(.working)
        case .done: liveActivity.show(.done)
        }
    }

    /// Klick auf die Live Activity (blindchat://open) öffnet den Chat.
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme == "blindchat" }) { showPanel() }
    }

    /// BlindChat läuft schon und wird erneut geöffnet (Finder, Spotlight, Anmeldeobjekt): Chat zeigen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    private func showPanel() {
        unseenAnswer = false
        if !panel.isVisible { positionBelowStatusItem() }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        model.focusToken += 1
        updateStatusIcon()
    }

    /// Fenster direkt unter dem Menüleisten-Symbol, rechtsbündig am Bildschirmrand begrenzt.
    private func positionBelowStatusItem() {
        guard let button = statusItem.button, let bw = button.window,
              let screen = bw.screen ?? NSScreen.main else { panel.positionOnActiveScreen(); return }
        let iconFrame = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let size = panel.frame.size
        let vf = screen.visibleFrame
        var x = iconFrame.midX - size.width / 2
        x = min(max(x, vf.minX + 8), vf.maxX - size.width - 8)
        let y = iconFrame.minY - size.height - 6
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: max(vf.minY + 8, y).rounded()))
    }

    private func hidePanel() {
        dictation.stop()
        panel.orderOut(nil)
        updateStatusIcon()   // vor NSApp.hide: macOS erlaubt neue Activities nur aus dem Vordergrund
        // Fokus an die vorherige App zurückgeben, sofern kein anderes Fenster offen ist.
        if settingsWindow?.isVisible != true { NSApp.hide(nil) }
    }

    // MARK: - Screenshots

    private var captureScreen: NSScreen { panel.screen ?? NSScreen.main ?? NSScreen.screens[0] }

    private func captureFullScreen() {
        guard !capturing else { return }
        capturing = true
        let screen = captureScreen
        Task {
            defer { capturing = false }
            do {
                let image = try await ScreenCapture.captureScreen(screen)
                addImage(image)
            } catch {
                handleCaptureError(error)
            }
        }
    }

    private func captureRegion() {
        guard !capturing else { return }
        capturing = true
        let screen = captureScreen
        Task {
            do {
                // Erst den Bildschirm ohne Chatfenster einfrieren, dann darauf den Bereich wählen.
                let image = try await ScreenCapture.captureScreen(screen)
                panel.orderOut(nil)
                selectingRegion = true
                regionSelector.select(on: screen, image: image) { cropped in
                    self.capturing = false
                    self.selectingRegion = false
                    if let cropped { self.addImage(cropped) }
                    self.showPanel()
                }
            } catch {
                capturing = false
                handleCaptureError(error)
            }
        }
    }

    private func addImage(_ cg: CGImage) {
        if let att = ImageAttachment(cgImage: cg) {
            model.pendingImages.append(att)
            model.statusNote = nil
        }
        model.focusToken += 1
    }

    private func handleCaptureError(_ error: Error) {
        model.statusNote = error.localizedDescription
        if !ScreenCapture.hasPermission { ScreenCapture.requestPermission() }
    }

    // MARK: - Einstellungen

    @objc func showSettings() {
        if settingsWindow == nil {
            // Höhe an den Bildschirm anpassen; der Inhalt scrollt, das Fenster ist größenveränderlich.
            let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            let height = min(760, visible.height - 80)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: height),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "BlindChat"
            w.isReleasedWhenClosed = false
            let host = NSHostingController(rootView: SettingsView(setup: setup, updater: updater))
            host.sizingOptions = []
            w.contentViewController = host
            w.setContentSize(NSSize(width: 480, height: height))
            w.contentMinSize = NSSize(width: 420, height: 320)
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        Task { await setup.refresh() }
    }

    #if DEBUG
    private func installDebugHook() {
        DebugHook.shared = DebugHook { [weak self] cmd, arg in
            guard let self else { return "gone" }
            switch cmd {
            case "show": showPanel(); return "ok"
            case "hide": hidePanel(); return "ok"
            case "toggle-hotkey": togglePanel(); return "ok"
            case "type": model.draft = arg; return "ok"
            case "send": model.send(); return "ok"
            case "stop": model.stopGenerating(); return "ok"
            case "la": return "state=\(activityState) phase=\(String(describing: liveActivity.phase)) error=\(liveActivity.lastError ?? "-") all=[\(liveActivity.debugInfo)]"
            case "region": captureRegion(); return "ok"
            case "quote": model.pendingQuote = arg; return "ok"
            case "img":
                guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: arg) as CFURL, nil),
                      let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return "bad image" }
                addImage(cg); return "ok"
            case "new": model.reset(); return "ok"
            case "full": captureFullScreen(); return "ok"
            case "settings": showSettings(); return "ok"
            case "settings-frame": return "\(settingsWindow?.frame ?? .zero) content=\(settingsWindow?.contentLayoutRect ?? .zero) visible=\(NSScreen.main?.visibleFrame ?? .zero)"
            case "dictate": toggleDictation(); return "ok"
            case "web": ClaudeCLI.webAccess = arg == "on"; return "web=\(ClaudeCLI.webAccess)"
            case "recall": return "\(model.recallLast()) editing=\(model.editingLast) draft=\(model.draft)"
            case "regen": model.regenerate(); return "ok"
            case "login":
                do {
                    if arg == "on" { try SMAppService.mainApp.register() } else if arg == "off" { try SMAppService.mainApp.unregister() }
                } catch { return "error \(error)" }
                return "status=\(SMAppService.mainApp.status.rawValue)"
            case "setkey":
                // "dictate 17 2048" = Diktieren auf ⌥T
                let p = arg.split(separator: " ")
                guard p.count == 3, let a = ShortcutAction(rawValue: String(p[0])), let k = UInt32(p[1]), let m = UInt32(p[2]) else { return "bad" }
                setup.setShortcut(Shortcut(keyCode: k, carbonModifiers: m), for: a); return "ok"
            case "dict-state": return "rec=\(dictation.isRecording) err=\(dictation.error ?? "-") mic=\(Dictation.micAllowed) speech=\(Dictation.speechAllowed) draft=\(model.draft) buffers=\(Dictation.debugBuffers) peak=\(Dictation.debugPeak) \(dictation.debugInfo)"
            case "localkey": return "\(String(describing: setup.localAction(for: Shortcut(keyCode: UInt32(arg.split(separator: " ").last.flatMap { UInt32($0) } ?? 0), carbonModifiers: arg.hasPrefix("opt") ? 2048 : arg.hasPrefix("cmd") ? 256 : 0))))"
            case "update-check": Task { await self.updater.check() }; return "ok"
            case "update-state": return "\(updater.state) current=\(updater.currentVersion)"
            case "update-install": Task { await self.updater.install() }; return "ok"
            case "key":
                // Simuliert einen Tastendruck im Chatfenster (z. B. "53" für Esc, "cmd 45" für ⌘N).
                let p = arg.split(separator: " ")
                let cmdFlag = p.first == "cmd"
                let code = UInt16(p.last ?? "") ?? 0
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: cmdFlag ? .command : [],
                                            timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                            characters: cmdFlag ? (code == 45 ? "n" : code == 11 ? "b" : code == 15 ? "r" : "") : "\u{1b}",
                                            charactersIgnoringModifiers: cmdFlag ? (code == 45 ? "n" : code == 11 ? "b" : code == 15 ? "r" : "") : "\u{1b}",
                                            isARepeat: false, keyCode: code) {
                    panel.sendEvent(e)
                }
                return "ok"
            case "frames":
                let b = statusItem.button!
                let icon = b.window!.convertToScreen(b.convert(b.bounds, to: nil))
                return "icon=\(icon) panel=\(panel.frame) visible=\(panel.isVisible) screen=\(panel.screen?.frame ?? .zero)"
            case "snap-chat": return DebugHook.shared?.snapshot(panel, name: arg.isEmpty ? "chat" : arg) ?? ""
            case "snap-settings":
                guard let w = settingsWindow else { return "none" }
                return DebugHook.shared?.snapshot(w, name: arg.isEmpty ? "settings" : arg) ?? ""
            case "state":
                let msgs = model.messages.map { "\($0.role): \($0.text.prefix(300).replacingOccurrences(of: "\n", with: "⏎")) [q:\($0.quote ?? "-")] [img:\($0.images.count)] [act:\($0.activity ?? "-")]" }
                return """
                panelVisible=\(panel.isVisible) key=\(panel.isKeyWindow) busy=\(model.isBusy)
                draft=\(model.draft)
                quote=\(model.pendingQuote ?? "-") images=\(model.pendingImages.map { "\($0.mediaType) \($0.data.count)B" })
                note=\(model.statusNote ?? "-")
                shortcut=\(setup.shortcut.display) error=\(setup.shortcutError ?? "-") warnings=\(setup.shortcutWarnings)
                claude=\(setup.claudePath ?? "-") loggedIn=\(String(describing: setup.loggedIn)) screen=\(ScreenCapture.hasPermission)
                messages:
                \(msgs.joined(separator: "\n"))
                """
            default: return "unknown"
            }
        }
    }
    #endif

    // MARK: - Aufräumen

    /// Leere Arbeitsordner eines abgestürzten Laufs entfernen.
    private func removeLeftoverTempDirs() {
        let tmp = FileManager.default.temporaryDirectory
        let items = (try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? []
        for url in items where url.lastPathComponent.hasPrefix("BlindChat-") {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
