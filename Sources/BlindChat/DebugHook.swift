#if DEBUG
import AppKit

/// Nur im Debug-Build: Fernsteuerung für automatisierte Tests über Distributed Notifications.
/// Snapshots der eigenen Fenster landen in $BLINDCHAT_TEST_DIR bzw. `defaults … testDir` (nie im Release-Build).
@MainActor
final class DebugHook {
    static var shared: DebugHook?
    private let dir: URL
    private let handler: (String, String) -> String

    init?(handler: @escaping (_ command: String, _ argument: String) -> String) {
        guard let path = ProcessInfo.processInfo.environment["BLINDCHAT_TEST_DIR"]
                ?? UserDefaults.standard.string(forKey: "testDir") else { return nil }
        dir = URL(fileURLWithPath: path)
        self.handler = handler
        DistributedNotificationCenter.default().addObserver(forName: .init("BlindChat.test"), object: nil, queue: .main) { note in
            let cmd = note.object as? String ?? ""
            let parts = cmd.split(separator: " ", maxSplits: 1).map(String.init)
            MainActor.assumeIsolated {
                let reply = self.handler(parts.first ?? "", parts.count > 1 ? parts[1] : "")
                try? reply.write(to: self.dir.appendingPathComponent("reply.txt"), atomically: true, encoding: .utf8)
            }
        }
    }

    func snapshot(_ window: NSWindow, name: String) -> String {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return "no view" }
        view.cacheDisplay(in: view.bounds, to: rep)
        let url = dir.appendingPathComponent("\(name).png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        return url.path
    }
}
#endif
