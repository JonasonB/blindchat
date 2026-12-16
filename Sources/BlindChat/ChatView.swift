import SwiftUI
import UniformTypeIdentifiers

/// Minimalistisches, einfarbiges Chatfenster.
struct ChatView: View {
    @ObservedObject var model: ChatModel
    @ObservedObject var updater: Updater
    @ObservedObject var dictation: Dictation
    var onDictate: () -> Void
    var onSettings: () -> Void
    var onCopyAndReturn: (String) -> Void = { _ in }
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            messagesList
            if let note = model.statusNote {
                Text(note).font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.bottom, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            composer
        }
        .frame(minWidth: 320, minHeight: 220)
        .background(.regularMaterial)
        .ignoresSafeArea(.container, edges: .top)
        .tint(.primary)
        .onChange(of: model.focusToken) { inputFocused = true }
        .onAppear { inputFocused = true }
        .overlay {
            if model.dropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.04)))
                    .overlay { Image(systemName: "paperclip").font(.system(size: 28, weight: .light)).foregroundStyle(.secondary) }
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: Leiste oben

    private var toolbar: some View {
        HStack(spacing: 14) {
            // Stecknadel links; das Symbol ist von Haus aus schmaler, darum etwas größer.
            IconButton(symbol: model.pinned ? "pin.fill" : "pin", size: 16,
                       help: model.pinned ? tr("Lösen – schließt sich wieder beim Klick daneben", "Unpin – closes again when you click outside") : tr("Anheften – bleibt offen beim Klick daneben", "Pin – stays open when you click outside")) {
                model.pinned.toggle()
            }
            Spacer()
            IconButton(symbol: "square.and.pencil", help: tr("Neuer Chat", "New Chat")) {
                model.reset(); model.focusToken += 1
            }
            .disabled(model.messages.isEmpty && model.pendingQuote == nil && model.pendingImages.isEmpty)
            IconButton(symbol: "gearshape", help: updater.available == nil ? tr("Einstellungen", "Settings") : tr("Update verfügbar – Einstellungen öffnen", "Update available – open Settings"),
                       action: onSettings)
                .overlay(alignment: .topTrailing) {
                    if updater.available != nil {
                        Circle().fill(.secondary).frame(width: 6, height: 6).offset(x: 1, y: 1)
                            .accessibilityLabel(tr("Update verfügbar", "Update available"))
                    }
                }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    // MARK: Nachrichten

    private var messagesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(model.messages) { msg in
                        MessageRow(message: msg,
                                   returnAppName: model.returnAppName,
                                   onCopyAndReturn: onCopyAndReturn,
                                   onRegenerate: msg.id == model.messages.last?.id && model.canRegenerate
                                       ? { model.regenerate() } : nil)
                            .id(msg.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            }
            .overlay {
                if model.messages.isEmpty {
                    Image(nsImage: GhostIcon.make(size: 34))
                        .foregroundStyle(.quaternary)
                        .help(tr("Nichts wird gespeichert", "Nothing is saved"))
                }
            }
            .onChange(of: model.messages.last?.text) { proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: model.messages.count) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    // MARK: Eingabe

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.editingLast {
                HStack(spacing: 6) {
                    Image(systemName: "pencil").font(.caption)
                    Text(tr("Letzte Nachricht bearbeiten", "Editing last message")).font(.callout)
                    Spacer()
                    IconButton(symbol: "xmark", size: 11, help: tr("Bearbeiten abbrechen", "Cancel editing")) { model.cancelEdit() }
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            }
            if model.pendingQuote != nil || !model.pendingImages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let quote = model.pendingQuote {
                            QuoteChip(text: quote) { model.pendingQuote = nil; model.focusToken += 1 }
                        }
                        ForEach(model.pendingImages) { img in
                            ThumbnailChip(image: img) {
                                model.pendingImages.removeAll { $0.id == img.id }
                                model.focusToken += 1
                            }
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField(tr("Frag Claude", "Ask Claude"), text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...8)
                    .focused($inputFocused)
                    .onKeyPress(.return, phases: .down) { press in
                        if press.modifiers.contains(.shift) || press.modifiers.contains(.option) {
                            model.draft += "\n"
                            return .handled
                        }
                        model.send()
                        return .handled
                    }
                    .padding(.vertical, 2)
                MicButton(recording: dictation.isRecording, level: dictation.level, action: onDictate)
                if model.isBusy {
                    IconButton(symbol: "stop.circle.fill", size: 19, help: tr("Abbrechen", "Stop")) { model.stopGenerating() }
                } else {
                    IconButton(symbol: "arrow.up.circle.fill", size: 19, help: tr("Senden", "Send")) { model.send() }
                        .disabled(!model.canSend)
                        .opacity(model.canSend ? 1 : 0.35)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .padding(.top, 4)
    }
}

/// Schlichter Symbol-Knopf ohne Rahmen.
/// Mikrofon: im Diktat füllt es sich grau von unten, so hoch wie der Sprechpegel.
struct MicButton: View {
    let recording: Bool
    let level: Float
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Image(systemName: "mic")
                    .foregroundStyle(.secondary)
                if recording {
                    Image(systemName: "mic.fill")
                        .foregroundStyle(.primary.opacity(0.75))
                        .mask(alignment: .bottom) {
                            GeometryReader { g in
                                Rectangle()
                                    .frame(height: g.size.height * CGFloat(0.22 + 0.78 * level))
                                    .frame(maxHeight: .infinity, alignment: .bottom)
                            }
                        }
                        .animation(.easeOut(duration: 0.12), value: level)
                }
            }
            .font(.system(size: 15, weight: .regular))
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(recording ? tr("Diktat beenden", "Stop dictation") : tr("Diktieren", "Dictate"))
    }
}

struct IconButton: View {
    let symbol: String
    var size: CGFloat = 14
    var help: String
    let action: () -> Void

    init(symbol: String, size: CGFloat = 14, help: String, action: @escaping () -> Void) {
        self.symbol = symbol; self.size = size; self.help = help; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .regular))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(help)
    }
}

struct MessageRow: View {
    let message: ChatMessage
    var returnAppName: String? = nil
    var onCopyAndReturn: (String) -> Void = { _ in }
    var onRegenerate: (() -> Void)? = nil

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 36)
                VStack(alignment: .trailing, spacing: 6) {
                    if let q = message.quote {
                        Text(q).lineLimit(3).font(.callout).foregroundStyle(.secondary)
                            .padding(.leading, 10)
                            .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 2) }
                    }
                    if !message.images.isEmpty {
                        HStack {
                            ForEach(message.images) { att in
                                if att.kind == .image {
                                    Image(nsImage: att.thumbnail).resizable().scaledToFit()
                                        .frame(maxHeight: 80)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                } else {
                                    AttachmentPreview(attachment: att)
                                        .frame(width: 140, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }
                    }
                    if !message.text.isEmpty {
                        Text(message.text).textSelection(.enabled)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.08)))
                    }
                }
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                if message.text.isEmpty && message.isStreaming {
                    if let activity = message.activity {
                        ActivityLine(text: activity)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                } else {
                    MarkdownView(text: message.text)
                    if message.isStreaming, let activity = message.activity { ActivityLine(text: activity) }
                    if !message.isStreaming && !message.text.isEmpty {
                        HStack(spacing: 2) {
                            CopyButton(text: message.text)
                            if let app = returnAppName {
                                IconButton(symbol: "arrow.uturn.backward", size: 12,
                                           help: tr("Kopieren und zurück zu \(app)", "Copy and return to \(app)")) { onCopyAndReturn(message.text) }
                            }
                            if let onRegenerate {
                                IconButton(symbol: "arrow.clockwise", size: 12, help: tr("Neu generieren", "Regenerate"), action: onRegenerate)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .error:
            VStack(alignment: .leading, spacing: 6) {
                Label { Text(message.text).textSelection(.enabled) } icon: { Image(systemName: "exclamationmark.circle") }
                    .foregroundStyle(.secondary).font(.callout)
                if let onRegenerate {
                    IconButton(symbol: "arrow.clockwise", size: 12, help: tr("Erneut versuchen", "Try again"), action: onRegenerate)
                        .padding(.leading, -4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Dezente Zeile, solange Claude sucht oder eine Seite liest.
struct ActivityLine: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "globe")
            .font(.callout).foregroundStyle(.secondary)
            .symbolEffect(.pulse, options: .repeating)
    }
}

struct QuoteChip: View {
    let text: String
    let onRemove: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "text.quote").foregroundStyle(.tertiary)
            Text(text).font(.callout).lineLimit(2).truncationMode(.tail)
                .frame(maxWidth: 240, alignment: .leading)
            Button(action: onRemove) { Image(systemName: "xmark").font(.caption2.weight(.semibold)) }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help(tr("Entfernen", "Remove"))
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Kleine Vorschau eines Anhangs: Bild als Miniatur, Dateien mit Symbol und Namen.
struct AttachmentPreview: View {
    let attachment: ImageAttachment
    var body: some View {
        if attachment.kind == .image {
            Image(nsImage: attachment.thumbnail).resizable().scaledToFill()
        } else {
            HStack(spacing: 6) {
                Image(nsImage: attachment.thumbnail).resizable().scaledToFit().frame(width: 24, height: 24)
                Text(attachment.name ?? tr("Datei", "File")).font(.caption).lineLimit(2).truncationMode(.middle)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.06))
        }
    }
}

struct ThumbnailChip: View {
    let image: ImageAttachment
    let onRemove: () -> Void
    var body: some View {
        AttachmentPreview(attachment: image)
            .frame(width: image.kind == .image ? 72 : 140, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(.ultraThickMaterial))
                }
                .buttonStyle(.borderless).padding(3).help(tr("Entfernen", "Remove"))
            }
    }
}

/// Kopiert eine Antwort (als Markdown-Text) in die Zwischenablage.
struct CopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        IconButton(symbol: copied ? "checkmark" : "doc.on.doc", size: 12, help: copied ? tr("Kopiert", "Copied") : tr("Kopieren", "Copy")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
        }
        .padding(.leading, -4)
    }
}
