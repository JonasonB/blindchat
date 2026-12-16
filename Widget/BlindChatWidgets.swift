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
                .accessibilityLabel("Antwort da")
        } else {
            // Drei Punkte, einer hervorgehoben – wie das Tippen bei Claude.
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().frame(width: 4, height: 4).opacity(i == state.step ? 1 : 0.35)
                }
            }
            .accessibilityLabel("Claude antwortet")
        }
    }
}

struct BlindChatLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BlindChatActivityAttributes.self) { ctx in
            StatusSymbol(state: ctx.state)
                .font(.title3)
                .padding(12)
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
