import AVFoundation
import Speech

/// Neue Spracherkennung ab macOS 26 (SpeechAnalyzer), komplett auf dem Mac.
/// - Apple-Chip: `SpeechTranscriber`, das hochwertige Modell (wie Notizen/Sprachmemos).
/// - Sonst (z. B. Intel): `DictationTranscriber`, das Diktat-Modell.
/// Fehlt das Sprachmodell, lädt macOS es einmalig herunter.
@available(macOS 26.0, *)
@MainActor
final class ModernDictation {
    enum Kind { case speech, dictation }

    /// Welche Variante auf diesem Mac für diese Sprache in Frage kommt (ohne Download).
    static func kind(for locales: [Locale]) async -> (Kind, Locale)? {
        var speechOK = SpeechTranscriber.isAvailable
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "debugForceDictationTranscriber") { speechOK = false }
        #endif
        if speechOK {
            for l in locales { if let s = await SpeechTranscriber.supportedLocale(equivalentTo: l) { return (.speech, s) } }
        }
        for l in locales { if let s = await DictationTranscriber.supportedLocale(equivalentTo: l) { return (.dictation, s) } }
        return nil
    }

    var onText: ((String) -> Void)?
    /// Sprechpegel 0…1, aus dem Audio-Thread.
    nonisolated(unsafe) var onLevel: ((Float) -> Void)?
    var onStatus: ((String?) -> Void)?
    /// Erkennung endete von selbst mit Fehler (nicht durch stop()).
    var onFailure: ((Error) -> Void)?
    /// Alle Ergebnisse sind da (nach stop()).
    var onFinished: (() -> Void)?

    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var finalized = ""
    private var volatile = ""
    private(set) var kind: Kind = .dictation
    private var stopping = false

    /// Bereitet Modul und Sprachmodell vor und startet die Aufnahme. Wirft, wenn es nicht geht.
    func start(locales: [Locale]) async throws {
        guard let (kind, locale) = await Self.kind(for: locales) else { throw ModernError.unsupported }
        self.kind = kind
        let module: any SpeechModule
        switch kind {
        case .speech: module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        case .dictation: module = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
        }

        // Sprachmodell sicherstellen (einmaliger Download über macOS).
        let status = await AssetInventory.status(forModules: [module])
        if status == .unsupported { throw ModernError.unsupported }
        if status != .installed {
            onStatus?(tr("Lade Sprachmodell (einmalig) …", "Downloading speech model (one time) …"))
            _ = try? await AssetInventory.reserve(locale: locale)
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
            onStatus?(nil)
        }

        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw ModernError.unsupported
        }
        let micFormat = engine.inputNode.outputFormat(forBus: 0)
        guard micFormat.channelCount > 0, micFormat.sampleRate > 0 else { throw ModernError.noMicrophone }
        guard let converter = AVAudioConverter(from: micFormat, to: target) else { throw ModernError.unsupported }

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        input = continuation
        finalized = ""; volatile = ""; stopping = false

        let analyzer = SpeechAnalyzer(modules: [module])
        self.analyzer = analyzer

        // Ergebnisse: Endgültiges anhängen, Vorläufiges laufend ersetzen.
        resultsTask = Task { [weak self] in
            do {
                switch module {
                case let m as SpeechTranscriber:
                    for try await r in m.results { self?.receive(String(r.text.characters), final: r.isFinal) }
                case let m as DictationTranscriber:
                    for try await r in m.results { self?.receive(String(r.text.characters), final: r.isFinal) }
                default: break
                }
            } catch {
                #if DEBUG
                ModernDebug.error = "results: \(error)"
                #endif
                if let self, !self.stopping { self.onFailure?(error) }
            }
            self?.onFinished?()
        }

        engine.inputNode.removeTap(onBus: 0)
        let levelOut = onLevel
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: micFormat) { buffer, _ in
            levelOut?(AudioLevel.of(buffer))
            let ratio = target.sampleRate / micFormat.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var fed = false
            var err: NSError?
            converter.convert(to: out, error: &err) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true; status.pointee = .haveData; return buffer
            }
            #if DEBUG
            if let err { ModernDebug.error = "conv: \(err.code)" }
            #endif
            if err == nil, out.frameLength > 0 {
                #if DEBUG
                ModernDebug.yields += 1
                #endif
                continuation.yield(AnalyzerInput(buffer: out))
            }
        }
        engine.prepare()
        do { try engine.start() } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw ModernError.noMicrophone
        }
        try await analyzer.start(inputSequence: stream)
    }

    private func receive(_ text: String, final: Bool) {
        #if DEBUG
        ModernDebug.results += 1
        #endif
        if final {
            finalized = Self.join(finalized, text)
            volatile = ""
        } else {
            volatile = text
        }
        onText?(Self.join(finalized, volatile))
    }

    private static func join(_ a: String, _ b: String) -> String {
        let a = a.trimmingCharacters(in: .whitespaces), b = b.trimmingCharacters(in: .whitespaces)
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return a + " " + b
    }

    /// Aufnahme beenden; Restliches wird noch fertig erkannt.
    func stop() {
        guard !stopping else { return }
        stopping = true
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        input?.finish()
        input = nil
        let analyzer = self.analyzer
        self.analyzer = nil
        Task { try? await analyzer?.finalizeAndFinishThroughEndOfInput() }
    }

    enum ModernError: Error { case unsupported, noMicrophone }
}

#if DEBUG
enum ModernDebug {
    nonisolated(unsafe) static var yields = 0
    nonisolated(unsafe) static var results = 0
    nonisolated(unsafe) static var error = "-"
}
#endif
