import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Gemeinsamer Typ für App und Widget-Erweiterung (Widget/Shared.swift ist eine Kopie).
/// Enthält bewusst nur den Status – macOS verwaltet und speichert Activities selbst.
@available(macOS 27.3, *)
struct BlindChatActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var done: Bool
        /// Welcher der drei Punkte gerade hervorgehoben ist (Animation).
        var step: Int = 0
    }
}

/// Live Activity in der Menüleiste (macOS 27.3+): Punkte, solange Claude antwortet oder ein
/// Bildschirmfoto entsteht und der Chat zu ist; Haken, wenn die Antwort da ist.
@MainActor
final class LiveActivityController {
    enum Phase { case working, done }
    private var current: Any?
    private var animation: Timer?
    private var step = 0
    private(set) var phase: Phase?
    private(set) var lastError: String?

    /// Solange Reste eines früheren Laufs beendet werden, keine neue Activity starten –
    /// sonst trifft das Beenden auch die neue.
    private var cleaningUp = false
    private var pending: Phase?

    func show(_ phase: Phase) {
        if cleaningUp { pending = phase; return }
        guard #available(macOS 27.3, *), phase != self.phase else { return }
        let content = ActivityContent(state: BlindChatActivityAttributes.ContentState(done: phase == .done), staleDate: nil)
        if let a = current as? Activity<BlindChatActivityAttributes>, a.activityState == .active {
            self.phase = phase
            Task { await a.update(content) }
            animate(phase == .working)
            return
        }
        do {
            current = try Activity.request(attributes: BlindChatActivityAttributes(), content: content)
            self.phase = phase
            lastError = nil
            animate(phase == .working)
        } catch {
            current = nil
            self.phase = nil
            lastError = "\(error)"
        }
    }

    var debugInfo: String {
        guard #available(macOS 27.3, *) else { return "n/a" }
        return Activity<BlindChatActivityAttributes>.activities.map { "\($0.id.prefix(8)) \($0.activityState) done=\($0.content.state.done)" }.joined(separator: ", ")
    }

    /// Die Menüleiste spielt Symbol-Animationen nicht ab – darum schaltet die App die Punkte selbst weiter.
    private func animate(_ on: Bool) {
        animation?.invalidate(); animation = nil
        guard on else { return }
        step = 0
        animation = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, #available(macOS 27.3, *),
                      let a = self.current as? Activity<BlindChatActivityAttributes>, self.phase == .working else { return }
                self.step = (self.step + 1) % 3
                let content = ActivityContent(state: BlindChatActivityAttributes.ContentState(done: false, step: self.step), staleDate: nil)
                Task { await a.update(content) }
            }
        }
    }

    func end() {
        pending = nil
        animate(false)
        guard phase != nil || current != nil else { return }
        current = nil
        phase = nil
        endAll()
    }

    /// Beim Start: Activities eines früheren Laufs (z. B. nach einem Absturz) beenden und abwarten.
    func cleanUpPreviousRun() {
        guard #available(macOS 27.3, *) else { return }
        let old = Activity<BlindChatActivityAttributes>.activities
        guard !old.isEmpty else { return }
        cleaningUp = true
        Task {
            for a in old { await a.end(nil, dismissalPolicy: .immediate) }
            cleaningUp = false
            if let p = pending { pending = nil; show(p) }
        }
    }

    /// Beendet alle Activities dieser App.
    func endAll() {
        guard #available(macOS 27.3, *) else { return }
        for a in Activity<BlindChatActivityAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
