// Kopie des Attribut-Typs aus Sources/BlindChat/LiveActivity.swift – beide müssen gleich bleiben.
import Foundation
import ActivityKit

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

