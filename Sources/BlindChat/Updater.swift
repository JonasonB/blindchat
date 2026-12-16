import AppKit
import CryptoKit

/// Sucht auf GitHub nach einer neueren Version, lädt sie, prüft sie und ersetzt die App.
/// Kontakt nur zu api.github.com/github.com, über eine flüchtige Verbindung ohne Cache auf der Platte.
@MainActor
final class Updater: ObservableObject {
    static let repo = "JonasonB/blindchat"

    struct Release: Equatable {
        let version: String
        let pageURL: URL
        let zipURL: URL
        let sha256: String?
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case downloading
        case installing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastCheck: Date?

    /// Automatisch beim Start und einmal täglich suchen.
    static var autoCheck: Bool {
        get { UserDefaults.standard.object(forKey: "autoUpdateCheck") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoUpdateCheck") }
    }

    var currentVersion: String {
        #if DEBUG
        if let fake = UserDefaults.standard.string(forKey: "debugFakeVersion") { return fake }
        #endif
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var available: Release? {
        if case .available(let r) = state { return r }
        return nil
    }

    private var timer: Timer?
    private lazy var session = URLSession(configuration: .ephemeral)

    func startAutomaticChecks() {
        timer?.invalidate()
        guard Self.autoCheck else { return }
        Task { try? await Task.sleep(for: .seconds(5)); await check(silent: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check(silent: true) }
        }
    }

    func stopAutomaticChecks() { timer?.invalidate(); timer = nil }

    // MARK: Prüfen

    func check(silent: Bool = false) async {
        switch state { case .checking, .downloading, .installing: return; default: break }
        if !silent { state = .checking }
        do {
            var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("BlindChat-Updater", forHTTPHeaderField: "User-Agent")
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, resp) = try await session.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.message(tr("GitHub antwortet nicht wie erwartet.", "GitHub did not respond as expected.")) }
            let release = try Self.parse(data)
            lastCheck = Date()
            if Self.isNewer(release.version, than: currentVersion) {
                state = .available(release)
            } else {
                state = .upToDate
            }
        } catch {
            if silent { if case .checking = state { state = .idle } } else { state = .failed(Self.describe(error)) }
        }
    }

    private static func parse(_ data: Data) throws -> Release {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = json["assets"] as? [[String: Any]],
              let zip = assets.first(where: { ($0["name"] as? String) == "BlindChat.zip" }),
              let zipURL = (zip["browser_download_url"] as? String).flatMap(URL.init(string:))
        else { throw UpdateError.message(tr("Das neueste Release enthält keine BlindChat.zip.", "The latest release has no BlindChat.zip.")) }
        let digest = (zip["digest"] as? String).flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return Release(version: version, pageURL: page, zipURL: zipURL, sha256: digest)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Installieren

    func install() async {
        guard let release = available else { return }
        // Startet macOS die App aus einem Schutzordner (App Translocation, z. B. direkt aus
        // „Downloads“ geöffnet), wird die App an ihrem echten Ort ersetzt.
        let target = Self.originalLocation(of: Bundle.main.bundleURL)
        let parent = target.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            state = .failed(tr("Kein Schreibrecht für \(parent.path). Lade das Update von GitHub und ersetze die App von Hand.", "No write access to \(parent.path). Download the update from GitHub and replace the app manually."))
            return
        }
        state = .downloading
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("BlindChat-Update-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let (tmp, resp) = try await session.download(from: release.zipURL)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.message(tr("Download fehlgeschlagen.", "Download failed.")) }
            let zip = work.appendingPathComponent("BlindChat.zip")
            try FileManager.default.moveItem(at: tmp, to: zip)

            if let expected = release.sha256?.lowercased() {
                let actual = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
                guard actual == expected else { throw UpdateError.message(tr("Prüfsumme stimmt nicht, Update verworfen.", "Checksum mismatch, update discarded.")) }
            }

            state = .installing
            let extracted = work.appendingPathComponent("neu", isDirectory: true)
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, extracted.path])
            // Name des App-Ordners unabhängig von Groß-/Kleinschreibung (blindchat.app ab 1.7).
            let newApp = try FileManager.default.contentsOfDirectory(at: extracted, includingPropertiesForKeys: nil)
                .first { $0.pathExtension == "app" } ?? extracted.appendingPathComponent("blindchat.app")
            try Self.verify(newApp, expectedVersion: release.version)

            try Self.replaceAndRelaunch(target: target, newApp: newApp, work: work)
            NSApp.terminate(nil)
        } catch {
            try? FileManager.default.removeItem(at: work)
            state = .failed(Self.describe(error))
        }
    }

    /// Neue App muss gültig signiert sein, dieselbe Bundle-ID haben und die erwartete Version tragen.
    private static func verify(_ app: URL, expectedVersion: String) throws {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info["CFBundleShortVersionString"] as? String == expectedVersion
        else { throw UpdateError.message(tr("Die heruntergeladene App passt nicht zu blindchat \(expectedVersion).", "The downloaded app does not match blindchat \(expectedVersion).")) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        p.arguments = ["--verify", "--deep", "--strict", app.path]
        p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError.message(tr("Die Signatur der heruntergeladenen App ist ungültig.", "The signature of the downloaded app is invalid.")) }
    }

    /// Echter Ort der App, falls macOS sie aus einem schreibgeschützten Zwischenordner startet.
    static func originalLocation(of url: URL) -> URL {
        guard url.path.contains("/AppTranslocation/"),
              let lib = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW),
              let sym = dlsym(lib, "SecTranslocateCreateOriginalPathForURL") else { return url }
        typealias Original = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        let original = unsafeBitCast(sym, to: Original.self)
        guard let result = original(url as CFURL, nil)?.takeRetainedValue() else { return url }
        return result as URL
    }

    /// Ein kleines Skript wartet, bis BlindChat beendet ist, tauscht die App aus und startet sie neu.
    private static func replaceAndRelaunch(target: URL, newApp: URL, work: URL) throws {
        let script = """
        while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.2; done
        /bin/rm -rf "$2.alt"
        /bin/mv "$2" "$2.alt" && /usr/bin/ditto "$3" "$2" && /bin/rm -rf "$2.alt" || { /bin/rm -rf "$2"; /bin/mv "$2.alt" "$2"; }
        /usr/bin/xattr -dr com.apple.quarantine "$2" 2>/dev/null
        /usr/bin/open "$2"
        /bin/rm -rf "$4"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "blindchat-update", String(ProcessInfo.processInfo.processIdentifier),
                       target.path, newApp.path, work.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
    }

    private static func run(_ tool: String, _ args: [String]) async throws {
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw UpdateError.message(tr("Entpacken fehlgeschlagen.", "Unzipping failed.")) }
        }.value
    }

    enum UpdateError: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
    }

    private static func describe(_ error: Error) -> String {
        if let u = error as? UpdateError { return u.localizedDescription }
        if (error as? URLError)?.code == .notConnectedToInternet { return tr("Keine Internetverbindung.", "No internet connection.") }
        return error.localizedDescription
    }
}
