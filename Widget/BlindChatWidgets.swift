import WidgetKit
import SwiftUI
import ActivityKit

/// Live Activity in der Menüleiste. Nur Symbole, nie Chat-Inhalte.
@main
struct BlindChatWidgets: WidgetBundle {
    var body: some Widget { BlindChatLiveActivity() }
}

struct StatusSymbol: View {
    let state: BlindChatActivityAttributes.ContentState
    var body: some View {
        if state.done {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .accessibilityLabel(isGerman ? "Antwort da" : "Answer ready")
        } else {
            // Drei Punkte, einer hervorgehoben – wie das Tippen bei Claude.
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().frame(width: 4, height: 4).opacity(i == state.step ? 1 : 0.35)
                }
            }
            .accessibilityLabel(isGerman ? "Claude antwortet" : "Claude is answering")
        }
    }
}

struct BlindChatLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BlindChatActivityAttributes.self) { ctx in
            // Aufgeklappte Ansicht (erster Klick klappt auf, das macht macOS selbst):
            // als Ganzes klickbar, öffnet den Chat.
            Link(destination: URL(string: "blindchat://open")!) {
                HStack(spacing: 10) {
                    StatusSymbol(state: ctx.state)
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 13, weight: .medium)).opacity(0.6)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .widgetURL(URL(string: "blindchat://open"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) { StatusSymbol(state: ctx.state) }
            } compactLeading: {
                StatusSymbol(state: ctx.state)
            } compactTrailing: {
                EmptyView()
            } minimal: {
                StatusSymbol(state: ctx.state)
            }
            .widgetURL(URL(string: "blindchat://open"))
        }
    }
}

/// Sprache der Live Activity: Deutsch nur bei deutscher Systemsprache.
private let isGerman = Locale.preferredLanguages.first?.hasPrefix("de") ?? false
