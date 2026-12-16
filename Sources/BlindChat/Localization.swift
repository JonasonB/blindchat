import Foundation

/// Sprache der Oberfläche: Deutsch, wenn macOS die App auf Deutsch zeigt, sonst Englisch.
/// Folgt der Systemsprache bzw. der App-Sprache unter Systemeinstellungen → Allgemein → Sprache & Region.
enum UILanguage {
    static let isGerman: Bool = Bundle.main.preferredLocalizations.first?.hasPrefix("de") ?? false
}

/// Text in beiden Sprachen: `tr("Deutsch", "English")`.
@inline(__always)
func tr(_ de: String, _ en: String) -> String { UILanguage.isGerman ? de : en }
