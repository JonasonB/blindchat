import AppKit
import Carbon.HIToolbox

/// Ein Tastenkürzel: virtueller Tastencode + Carbon-Modifier.
struct Shortcut: Equatable, Codable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let `default` = Shortcut(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(optionKey))

    init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    init(event: NSEvent) {
        keyCode = UInt32(event.keyCode)
        carbonModifiers = Self.carbon(from: event.modifierFlags)
    }

    static func carbon(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    var cocoaModifiers: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if carbonModifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        if carbonModifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if carbonModifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        if carbonModifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        return f
    }

    var display: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.keyName(keyCode)
    }

    static func keyName(_ code: UInt32) -> String {
        let special: [Int: String] = [
            kVK_Space: tr("Leertaste", "Space"), kVK_Return: "↩︎", kVK_Tab: "⇥", kVK_Escape: "Esc", kVK_Delete: "⌫",
            kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let s = special[Int(code)] { return s }
        // Zeichen über das aktuelle Tastaturlayout ermitteln.
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "#\(code)" }
        let layoutData = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = layoutData.withUnsafeBytes { raw -> OSStatus in
            UCKeyTranslate(raw.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(code),
                           UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "#\(code)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

/// Globales Tastenkürzel über die Carbon-API. Braucht keine Berechtigung.
final class HotKeyManager {
    enum RegistrationError: Error { case alreadyTaken, failed(OSStatus) }

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var action: (() -> Void)?
    private static let signature: OSType = 0x424C4348 // 'BLCH'

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let mgr = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { mgr.action?() }
            return noErr
        }, 1, &spec, me, &handlerRef)
    }

    func register(_ shortcut: Shortcut, action: @escaping () -> Void) throws {
        unregister()
        self.action = action
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        // Exklusiv registrieren: so meldet macOS, wenn eine andere App das Kürzel schon belegt hat.
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.carbonModifiers, id,
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &hotKeyRef)
        if status == OSStatus(eventHotKeyExistsErr) { throw RegistrationError.alreadyTaken }
        if status != noErr { throw RegistrationError.failed(status) }
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
    }
}

/// Sucht nach bekannten Konflikten für ein Kürzel.
enum ShortcutConflicts {
    static func check(_ s: Shortcut) -> [String] {
        var warnings: [String] = []

        // 1) Systemkürzel (Spotlight, Eingabequellen, Mission Control …)
        if let dict = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys") {
            let names: [String: String] = ["64": "Spotlight", "65": tr("Spotlight-Fenster", "Spotlight window"), "60": tr("Vorherige Eingabequelle", "Previous input source"),
                                           "61": tr("Nächste Eingabequelle", "Next input source"), "32": "Mission Control", "33": tr("App-Fenster", "Application windows"),
                                           "36": tr("Schreibtisch anzeigen", "Show Desktop"), "28": tr("Bildschirmfoto", "Screenshot"), "29": tr("Bildschirmfoto", "Screenshot"),
                                           "30": tr("Bildschirmfoto", "Screenshot"), "31": tr("Bildschirmfoto", "Screenshot"), "184": tr("Bildschirmfoto-Optionen", "Screenshot options")]
            for (key, value) in dict {
                guard let entry = value as? [String: Any], (entry["enabled"] as? Bool) == true || (entry["enabled"] as? Int) == 1,
                      let v = entry["value"] as? [String: Any], let params = v["parameters"] as? [Int], params.count >= 3 else { continue }
                let code = UInt32(params[1])
                let mods = Shortcut.carbon(from: NSEvent.ModifierFlags(rawValue: UInt(params[2])))
                if code == s.keyCode && mods == s.carbonModifiers {
                    let name = names[key] ?? tr("Systemkürzel", "system shortcut")
                    warnings.append(tr("Belegt von macOS (\(name)).", "Used by macOS (\(name))."))
                }
            }
        }

        // 2) Apps, die gern ⌥Leertaste o. Ä. belegen
        if s == .default || s == Shortcut(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(cmdKey)) {
            let candidates = ["com.anthropic.claudefordesktop": "Claude",
                              "com.openai.chat": "ChatGPT",
                              "com.raycast.macos": "Raycast",
                              "com.runningwithcrayons.Alfred": "Alfred"]
            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            for (bundle, name) in candidates.sorted(by: { $0.key < $1.key }) where running.contains(bundle) {
                warnings.append(tr("Evtl. auch von \(name) belegt.", "May also be used by \(name)."))
            }
        }
        if s.carbonModifiers == 0 { warnings.append(tr("Ohne ⌘ ⌥ ⌃ ⇧ blockiert das Kürzel das Tippen.", "Without ⌘ ⌥ ⌃ ⇧ the shortcut blocks typing.")) }
        return warnings
    }
}

/// Alle Aktionen mit Tastenkürzel. Jedes Kürzel ist in den Einstellungen änderbar.
enum ShortcutAction: String, CaseIterable, Identifiable, Codable {
    case openChat, newChat, dictate, captureScreen, captureRegion, copyAndReturn, closeChat, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openChat: tr("Chat öffnen/schließen", "Open/close chat")
        case .newChat: tr("Neuer Chat", "New chat")
        case .dictate: tr("Diktieren", "Dictate")
        case .captureScreen: tr("Bildschirm aufnehmen", "Capture screen")
        case .captureRegion: tr("Bereich aufnehmen", "Capture area")
        case .copyAndReturn: tr("Antwort kopieren und zurück", "Copy answer and return")
        case .closeChat: tr("Chat schließen", "Close chat")
        case .settings: tr("Einstellungen", "Settings")
        }
    }

    /// Gilt überall (systemweit) statt nur im geöffneten Chat.
    var isGlobal: Bool { self == .openChat }

    var defaultShortcut: Shortcut {
        switch self {
        case .openChat: .default
        case .newChat: Shortcut(keyCode: UInt32(kVK_ANSI_N), carbonModifiers: UInt32(cmdKey))
        case .dictate: Shortcut(keyCode: UInt32(kVK_ANSI_S), carbonModifiers: UInt32(optionKey))
        case .captureScreen: Shortcut(keyCode: UInt32(kVK_ANSI_B), carbonModifiers: UInt32(cmdKey))
        case .captureRegion: Shortcut(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: UInt32(cmdKey))
        case .copyAndReturn: Shortcut(keyCode: UInt32(kVK_Return), carbonModifiers: UInt32(cmdKey))
        case .closeChat: Shortcut(keyCode: UInt32(kVK_Escape), carbonModifiers: 0)
        case .settings: Shortcut(keyCode: UInt32(kVK_ANSI_Comma), carbonModifiers: UInt32(cmdKey))
        }
    }
}

extension Shortcut: Hashable {
    /// Ohne ⌘⌥⌃⇧ nur für Esc und F-Tasten erlaubt – sonst würde normales Tippen blockiert.
    static func allowedWithoutModifier(_ keyCode: UInt32) -> Bool {
        keyCode == UInt32(kVK_Escape) || (122...135).contains(Int(keyCode))
            || [96, 97, 98, 99, 100, 101, 103, 105, 107, 109, 111, 113, 118, 120].contains(Int(keyCode))
    }
}
