import AVFoundation
import Speech

/// Diktat über die Spracherkennung von macOS. Standard: nur auf dem Gerät
/// (`requiresOnDeviceRecognition`), damit kein Ton den Mac verlässt. Kann der Mac nicht
/// offline erkennen (oft bei Intel-Macs), lässt sich in den Einstellungen Apples
/// Server-Erkennung erlauben.
@MainActor
final class Dictation: ObservableObject {
    @Published private(set) var isRecording = false
    @Published var error: String?
    /// Der laufende Durchgang nutzt Apples Server (nur mit Erlaubnis).
    @Published private(set) var usesServer = false
    /// Aktueller Sprechpegel 0…1, für die Anzeige am Mikrofon.
    @Published private(set) var level: Float = 0

    /// Pegel aus dem Audio-Thread übernehmen (geglättet: schnell hoch, langsamer runter).
    nonisolated func report(level new: Float) {
        Task { @MainActor in
            let old = self.level
            self.level = new > old ? new : old * 0.6 + new * 0.4
        }
    }

    /// Erkannter Text bis jetzt (wird laufend aktualisiert).
    var onText: ((String) -> Void)?
    /// Zugriff wurde gerade erst erteilt, aber das Mikrofon startet nicht: App neu starten.
    var onNeedsRelaunch: (() -> Void)?
    /// Zwischenstand, z. B. „Lade Sprachmodell …“ (nil = ausblenden).
    var onStatus: ((String?) -> Void)?
    /// Beendet die neue Erkennung (macOS 26+), falls sie läuft.
    private var modernStop: (() -> Void)?
    /// Erkannter Text darf ins Eingabefeld (auch kurz nach dem Stoppen, bis die letzten Wörter fertig sind).
    private(set) var acceptsText = false
    /// Zählt Diktat-Durchgänge, damit ein alter Durchgang einen neuen nicht beendet.
    private var session = 0
    /// Name der zuletzt genutzten Erkennung (für Tests und Einstellungen).
    private(set) var engineName = ""

    /// Erlaubt Apples Server-Erkennung, wenn der Mac nicht offline erkennen kann. Standard: aus.
    static var allowServer: Bool {
        get { UserDefaults.standard.bool(forKey: "dictationServer") }
        set { UserDefaults.standard.set(newValue, forKey: "dictationServer") }
    }

    private let engine = AVAudioEngine()
    #if DEBUG
    nonisolated(unsafe) static var debugBuffers = 0
    nonisolated(unsafe) static var debugPeak: Float = 0
    var debugInfo = ""
    #endif
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Text aus früheren Abschnitten: Nach einer Sprechpause beginnt die Erkennung von vorn.
    private var committed = ""
    private var lastPartial = ""
    private var gotText = false
    private var stoppedByUser = false
    private var triedServerFallback = false

    func start() async {
        #if DEBUG
        debugInfo += " start(rec=\(isRecording))"
        #endif
        guard !isRecording else { return }
        error = nil
        triedServerFallback = false
        let wasUndetermined = Self.micStatus == .notDetermined || Self.speechStatus == .notDetermined
        guard await Self.requestAccess() else {
            error = tr("Diktat braucht Zugriff auf Mikrofon und Spracherkennung (Einstellungen → Berechtigungen).", "Dictation needs access to the microphone and speech recognition (Settings → Permissions).")
            return
        }
        // Ab macOS 26: neue Spracherkennung auf dem Mac (deutlich bessere Qualität).
        if #available(macOS 26.0, *) {
            session += 1
            let mySession = session
            let modern = ModernDictation()
            modern.onLevel = { [weak self] l in self?.report(level: l) }
            modern.onText = { [weak self] text in
                guard let self, self.acceptsText, self.session == mySession else { return }
                if !text.isEmpty { self.gotText = true }
                self.onText?(text)
            }
            modern.onStatus = { [weak self] s in self?.onStatus?(s) }
            modern.onFinished = { [weak self] in
                if self?.session == mySession { self?.acceptsText = false }
            }
            modern.onFailure = { [weak self] err in
                guard let self, self.isRecording, self.session == mySession else { return }
                self.isRecording = false
                self.acceptsText = false
                self.modernStop = nil
                modern.stop()
                if !self.stoppedByUser { self.error = Self.describe(err as NSError, locale: Locale.current) }
            }
            do {
                try await modern.start(locales: Self.dictationLocales())
                modernStop = { modern.stop() }
                engineName = modern.kind == .speech ? "SpeechTranscriber" : "DictationTranscriber"
                gotText = false
                stoppedByUser = false
                acceptsText = true
                isRecording = true
                return
            } catch ModernDictation.ModernError.unsupported {
                onStatus?(nil)   // weiter mit der klassischen Erkennung
            } catch ModernDictation.ModernError.noMicrophone {
                onStatus?(nil)
                if wasUndetermined { onNeedsRelaunch?() } else { error = tr("Mikrofon konnte nicht gestartet werden.", "The microphone could not be started.") }
                return
            } catch {
                onStatus?(nil)
                self.error = tr("Das Sprachmodell konnte nicht geladen werden (\(error.localizedDescription)).",
                                "The speech model could not be downloaded (\(error.localizedDescription)).")
                return
            }
        }
        engineName = "SFSpeechRecognizer"
        acceptsText = false
        guard let recognizer = Self.recognizer(), recognizer.isAvailable else {
            error = tr("Spracherkennung ist gerade nicht verfügbar. Ist das Diktat unter Systemeinstellungen → Tastatur eingeschaltet?", "Speech recognition is not available right now. Is Dictation turned on under System Settings → Keyboard?")
            return
        }
        let onDevice = recognizer.supportsOnDeviceRecognition && !(Self.offlineFailed && Self.allowServer)
        guard onDevice || Self.allowServer else {
            error = tr("Dieser Mac kann \(Self.languageName(recognizer.locale)) nicht offline erkennen. Du kannst in den Einstellungen unter „Diktat“ die Erkennung über Apple erlauben.", "This Mac can’t recognize \(Self.languageName(recognizer.locale)) offline. You can allow recognition via Apple in Settings under “Dictation”.")
            return
        }
        begin(with: recognizer, onDevice: onDevice, justGranted: wasUndetermined)
    }

    private func begin(with recognizer: SFSpeechRecognizer, onDevice: Bool, justGranted: Bool) {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = onDevice
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        self.request = request
        usesServer = !onDevice

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            // Direkt nach dem Erteilen liefert das Mikrofon oft noch kein Format, bis die App neu startet.
            if justGranted { onNeedsRelaunch?() } else { error = tr("Kein Mikrofon gefunden.", "No microphone found.") }
            return
        }
        input.removeTap(onBus: 0)
        #if DEBUG
        Self.debugBuffers = 0; Self.debugPeak = 0
        debugInfo = "locale=\(recognizer.locale.identifier) onDevice=\(onDevice) format=\(format)"
        #endif
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            #if DEBUG
            Self.debugBuffers += 1
            if let ch = buffer.floatChannelData?[0] {
                for i in 0..<Int(buffer.frameLength) { Self.debugPeak = max(Self.debugPeak, abs(ch[i])) }
            }
            #endif
            self.report(level: AudioLevel.of(buffer))
            request.append(buffer)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            if justGranted { onNeedsRelaunch?() } else { self.error = tr("Mikrofon konnte nicht gestartet werden.", "The microphone could not be started.") }
            return
        }
        isRecording = true
        committed = ""
        lastPartial = ""
        gotText = false
        stoppedByUser = false

        task = recognizer.recognitionTask(with: request) { [weak self] result, err in
            Task { @MainActor in
                guard let self else { return }
                #if DEBUG
                if let err { self.debugInfo += " err=\(err)" }
                #endif
                if let result { self.receive(result.bestTranscription.formattedString) }
                if let err {
                    self.handle(err, recognizer: recognizer, onDevice: onDevice)
                } else if result?.isFinal == true {
                    self.finish()
                }
            }
        }
    }

    /// Fehler der Erkennung: verständlich melden, bei Offline-Problemen ggf. auf Apple umschalten.
    private func handle(_ err: Error, recognizer: SFSpeechRecognizer, onDevice: Bool) {
        let userStopped = stoppedByUser
        finish()
        if userStopped && gotText { return }
        let ns = err as NSError
        // Abbruch durch uns selbst (Stopp-Knopf, Senden) ist kein Fehler.
        if userStopped && (ns.code == 216 || ns.code == 301 || ns.code == 1110 || ns.code == 203) { return }
        let nothingHeard = ns.code == 1110 || ns.code == 203
        // macOS meldet Offline-Erkennung manchmal als verfügbar, obwohl sie nicht läuft (z. B. Intel-Macs).
        // Dann merken, damit der Schalter für Apples Erkennung erscheint.
        if onDevice, !gotText, !nothingHeard {
            Self.offlineFailed = true
            if Self.allowServer, !triedServerFallback {
                triedServerFallback = true
                begin(with: recognizer, onDevice: false, justGranted: false)
                return
            }
            if !Self.allowServer {
                error = tr("Die Offline-Erkennung klappt auf diesem Mac nicht (\(ns.localizedDescription)). Unter Einstellungen → Diktat kannst du die Erkennung über Apple erlauben.",
                           "Offline recognition doesn’t work on this Mac (\(ns.localizedDescription)). You can allow recognition via Apple in Settings → Dictation.")
                return
            }
        }
        error = Self.describe(ns, locale: recognizer.locale)
    }

    /// Fügt Teilergebnisse zusammen. Beginnt die Erkennung nach einer Pause neu,
    /// bleibt der vorherige Abschnitt erhalten.
    private func receive(_ text: String) {
        guard isRecording else { return }
        let t = text.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { gotText = true }
        if !lastPartial.isEmpty && !t.isEmpty && Self.isRestart(previous: lastPartial, current: t) {
            committed += (committed.isEmpty ? "" : " ") + lastPartial
        }
        lastPartial = t
        onText?(committed.isEmpty ? t : (t.isEmpty ? committed : committed + " " + t))
    }

    /// Neuer Abschnitt, wenn das neue Teilergebnis nicht mehr mit dem bisherigen beginnt.
    static func isRestart(previous: String, current: String) -> Bool {
        let firstPrev = previous.lowercased().split(separator: " ").first ?? ""
        let firstCur = current.lowercased().split(separator: " ").first ?? ""
        return firstPrev != firstCur && current.count < previous.count + 2
    }

    /// Vom Nutzer beendet (Knopf, Kürzel, Senden, Fenster zu).
    /// Beendet das Diktat. `keepPending`: die letzten Wörter noch übernehmen (Mikrofon-Knopf);
    /// sonst (Senden, Neuer Chat, Fenster zu) sofort nichts mehr ins Eingabefeld schreiben.
    func stop(keepPending: Bool = false) {
        #if DEBUG
        debugInfo += " stop(rec=\(isRecording),keep=\(keepPending),s=\(session))"
        #endif
        guard isRecording else { return }
        stoppedByUser = true
        if let modernStop {
            self.modernStop = nil
            isRecording = false
            level = 0
            if !keepPending { acceptsText = false }
            modernStop()
            if keepPending {
                // Sicherheitsnetz, falls die Erkennung kein Ende meldet.
                let mySession = session
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(4))
                    if self?.session == mySession { self?.acceptsText = false }
                }
            }
            return
        }
        finish()
    }

    private func finish() {
        guard isRecording else { return }
        isRecording = false
        level = 0
        usesServer = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        task?.finish()
        task = nil
    }

    // MARK: - Fehlertexte

    static func isOfflineProblem(_ e: NSError) -> Bool {
        let m = e.localizedDescription.lowercased()
        return e.domain == "kLSRErrorDomain" || m.contains("on-device") || m.contains("asset") || m.contains("local")
    }

    static func describe(_ e: NSError, locale: Locale) -> String {
        let m = e.localizedDescription
        let lower = m.lowercased()
        if lower.contains("siri") || lower.contains("dictation") && lower.contains("disabled") || (e.domain == "kLSRErrorDomain" && e.code == 201) {
            return tr("Diktat ist in macOS ausgeschaltet. Schalte es unter Systemeinstellungen → Tastatur → Diktat ein und versuch es noch einmal.", "Dictation is turned off in macOS. Turn it on under System Settings → Keyboard → Dictation and try again.")
        }
        if e.code == 1110 || e.code == 203 || lower.contains("no speech") {
            return tr("Nichts gehört. Sprich nach dem Klick aufs Mikrofon direkt los.", "Didn’t hear anything. Start speaking right after clicking the microphone.")
        }
        if isOfflineProblem(e) {
            return tr("Die Offline-Erkennung für \(languageName(locale)) fehlt oder ist noch nicht geladen. Schalte das Diktat unter Systemeinstellungen → Tastatur ein, dann lädt macOS sie – oder erlaube in den Einstellungen die Erkennung über Apple.", "Offline recognition for \(languageName(locale)) is missing or not downloaded yet. Turn on Dictation under System Settings → Keyboard so macOS downloads it – or allow recognition via Apple in Settings.")
        }
        if e.code == 1101 || e.code == 1107 || e.code == 1700 || lower.contains("network") || lower.contains("connection") {
            return tr("Apples Spracherkennung ist gerade nicht erreichbar (\(m)).", "Apple’s speech recognition can’t be reached right now (\(m)).")
        }
        return tr("Diktat abgebrochen: \(m) (\(e.domain) \(e.code))", "Dictation stopped: \(m) (\(e.domain) \(e.code))")
    }

    static func languageName(_ locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    // MARK: - Berechtigungen

    static func requestAccess() async -> Bool {
        let speech: Bool = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVCaptureDevice.requestAccess(for: .audio)
    }

    static var micStatus: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    static var speechStatus: SFSpeechRecognizerAuthorizationStatus { SFSpeechRecognizer.authorizationStatus() }
    static var micAllowed: Bool { micStatus == .authorized }
    static var speechAllowed: Bool { speechStatus == .authorized }

    /// Sprachen fürs Diktat: Systemsprache, dann eine offline verfügbare Variante derselben Sprache.
    static func dictationLocales() -> [Locale] {
        var list = [Locale.current]
        if let l = recognizer()?.locale { list.append(l) }
        if let code = Locale.current.language.languageCode?.identifier { list.append(Locale(identifier: code)) }
        return list
    }

    /// Welche Erkennung blindchat auf diesem Mac nutzt (für die Einstellungen).
    static func engineDescription() async -> (name: String, modern: Bool) {
        if #available(macOS 26.0, *), let (kind, _) = await ModernDictation.kind(for: dictationLocales()) {
            return kind == .speech
                ? (tr("Neue Apple-Erkennung, auf dem Mac", "New Apple recognition, on this Mac"), true)
                : (tr("Apple-Diktatmodell, auf dem Mac", "Apple dictation model, on this Mac"), true)
        }
        return offlineAvailable
            ? (tr("Klassische Erkennung, auf dem Mac", "Classic recognition, on this Mac"), false)
            : (tr("auf diesem Mac nicht offline verfügbar", "not available offline on this Mac"), false)
    }

    /// Kann dieser Mac die aktuelle Sprache offline erkennen? (laut macOS und ohne gescheiterten Versuch)
    static var offlineAvailable: Bool { !offlineFailed && (recognizer()?.supportsOnDeviceRecognition ?? false) }

    /// Ein Offline-Versuch ist auf diesem Mac schon gescheitert.
    static var offlineFailed: Bool {
        get { UserDefaults.standard.bool(forKey: "offlineDictationFailed") }
        set { UserDefaults.standard.set(newValue, forKey: "offlineDictationFailed") }
    }

    /// Erkenner für die Sprache des Nutzers. Gibt es für Sprache + Region (z. B. en_DE) keinen
    /// Offline-Erkenner, wird eine andere Region derselben Sprache genommen (z. B. en_US).
    static func recognizer() -> SFSpeechRecognizer? {
        let current = Locale.current
        if let r = SFSpeechRecognizer(locale: current), r.supportsOnDeviceRecognition { return r }
        let lang = current.language.languageCode?.identifier ?? "de"
        let sameLanguage = SFSpeechRecognizer.supportedLocales()
            .filter { $0.language.languageCode?.identifier == lang }
            .sorted { rank($0) < rank($1) }
        // Gleiche Region zuerst, dann die verbreitetsten Varianten (en-US, en-GB, de-DE …).
        func rank(_ l: Locale) -> (Int, String) {
            let region = l.region?.identifier ?? ""
            if l.region == current.region { return (0, l.identifier) }
            if let i = ["US", "GB", "DE", "FR", "ES"].firstIndex(of: region) { return (1 + i, l.identifier) }
            return (9, l.identifier)
        }
        for locale in sameLanguage {
            if let r = SFSpeechRecognizer(locale: locale), r.supportsOnDeviceRecognition { return r }
        }
        return SFSpeechRecognizer(locale: current) ?? sameLanguage.first.flatMap { SFSpeechRecognizer(locale: $0) }
    }
}
