import AVFoundation
import Speech

/// Diktat über die Spracherkennung von macOS – ausschließlich auf dem Gerät
/// (`requiresOnDeviceRecognition`), damit kein Ton den Mac verlässt.
@MainActor
final class Dictation: ObservableObject {
    @Published private(set) var isRecording = false
    @Published var error: String?

    /// Erkannter Text bis jetzt (wird laufend aktualisiert).
    var onText: ((String) -> Void)?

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

    func start() async {
        guard !isRecording else { return }
        error = nil
        guard await Self.requestAccess() else {
            error = "Diktat braucht Zugriff auf Mikrofon und Spracherkennung (Systemeinstellungen → Datenschutz & Sicherheit)."
            return
        }
        let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
        guard let recognizer, recognizer.isAvailable else {
            error = "Spracherkennung ist gerade nicht verfügbar."
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            error = "Für \(recognizer.locale.identifier) gibt es auf diesem Mac keine Offline-Spracherkennung. Aktiviere das Diktat unter Systemeinstellungen → Tastatur, damit macOS sie lädt."
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else { error = "Kein Mikrofon gefunden."; return }
        input.removeTap(onBus: 0)
        #if DEBUG
        Self.debugBuffers = 0; Self.debugPeak = 0
        debugInfo = "locale=\(recognizer.locale.identifier) format=\(format)"
        #endif
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            #if DEBUG
            Self.debugBuffers += 1
            if let ch = buffer.floatChannelData?[0] {
                for i in 0..<Int(buffer.frameLength) { Self.debugPeak = max(Self.debugPeak, abs(ch[i])) }
            }
            #endif
            request.append(buffer)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            self.error = "Mikrofon konnte nicht gestartet werden."
            return
        }
        isRecording = true
        committed = ""
        lastPartial = ""

        task = recognizer.recognitionTask(with: request) { [weak self] result, err in
            Task { @MainActor in
                guard let self else { return }
                #if DEBUG
                if let err { self.debugInfo += " err=\(err)" }
                #endif
                if let result { self.receive(result.bestTranscription.formattedString) }
                if err != nil || result?.isFinal == true { self.stop() }
            }
        }
    }

    /// Fügt Teilergebnisse zusammen. Beginnt die Erkennung nach einer Pause neu,
    /// bleibt der vorherige Abschnitt erhalten.
    private func receive(_ text: String) {
        guard isRecording else { return }
        let t = text.trimmingCharacters(in: .whitespaces)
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

    func stop() {
        guard isRecording else { return }
        isRecording = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        task?.finish()
        task = nil
    }

    static func requestAccess() async -> Bool {
        let speech: Bool = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVCaptureDevice.requestAccess(for: .audio)
    }

    static var micAllowed: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    static var speechAllowed: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }
}
