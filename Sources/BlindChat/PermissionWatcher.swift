import AppKit
import AVFoundation
import Speech

/// Beobachtet die Berechtigungen. Wird eine in den Systemeinstellungen erteilt, während
/// blindchat läuft, startet die App sich selbst neu – manche Rechte greifen erst danach,
/// und das merkt sonst niemand.
@MainActor
final class PermissionWatcher {
    /// Darf jetzt neu gestartet werden? (z. B. nicht, während Claude antwortet)
    var canRelaunch: () -> Bool = { true }
    private var timer: Timer?
    private var last: Snapshot

    struct Snapshot: Equatable {
        var screen: Bool
        var mic: AVAuthorizationStatus
        var speech: SFSpeechRecognizerAuthorizationStatus
        @MainActor static var now: Snapshot {
            Snapshot(screen: ScreenCapture.hasPermission, mic: Dictation.micStatus, speech: Dictation.speechStatus)
        }
        var complete: Bool { screen && mic == .authorized && speech == .authorized }
    }

    init() { last = .now }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    private var pending = false

    func check() {
        let now = Snapshot.now
        defer { last = now }
        // Neu erteilt: Bildschirm (braucht immer einen Neustart) oder ein Recht, das vorher
        // abgelehnt war und jetzt in den Systemeinstellungen erlaubt wurde. Eine Zusage im
        // Dialog der App selbst (vorher „nicht gefragt“) greift sofort, dort kein Neustart.
        let screenGranted = !last.screen && now.screen
        let micGranted = last.mic == .denied && now.mic == .authorized
        let speechGranted = last.speech == .denied && now.speech == .authorized
        if screenGranted || micGranted || speechGranted { pending = true }
        if pending && canRelaunch() { AppRelaunch.relaunch() }
    }
}

enum AppRelaunch {
    static let reopenKey = "reopenChatAfterRelaunch"

    /// Beendet blindchat sauber und öffnet es wieder; danach geht der Chat auf.
    @MainActor static func relaunch() {
        UserDefaults.standard.set(true, forKey: reopenKey)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"",
                       "blindchat-relaunch", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        NSApp.terminate(nil)
    }
}
