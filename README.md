# blindchat

**English** · [Deutsch](README.de.md)

A fast incognito chat in the macOS menu bar. Behind it runs your locally installed **Claude Code** with your own login. History and images live only in memory.

- Open it by clicking the menu bar icon (a blindfolded ghost) or with **⌥ Space** (changeable). The window appears right below the icon.
- Selected text comes into the chat as a quote, via the Services menu or by pressing ⌘C right before opening. No special permission needed.
- **⌘B** captures the whole screen, **⌘R** an area. The chat window is never in the picture.
- **Dictation** with the microphone button next to Send or **⌥S**. Speech recognition runs on your Mac.
- **Esc** or a click outside closes the window, the chat stays until you quit. **⌘N** discards everything.
- **Attachments:** images, PDFs and text files via ⌘V, by dragging into the window or onto the menu bar icon.
- **Pin:** the pin keeps the window open even when you click outside.
- **Copy and return:** ⌘↩︎ copies the last answer and brings back the app you came from.
- All shortcuts are listed in Settings and can be changed there.
- **Internet access** on request: Claude searches the web and reads pages, with sources as links. Off by default.
- A button under each answer copies it to the clipboard.
- From macOS 27.3, a **Live Activity** next to the ghost shows running dots while Claude answers or while you select an area, and a checkmark when an answer arrives while the chat is closed.
- The interface is in English or German, following your macOS language.

## Requirements

- macOS 14 (Sonoma) or later, on Apple silicon and Intel Macs (universal app). The Live Activity needs macOS 27.3, so Apple silicon only.
- Your own Claude account and Claude Code, installed and signed in:

```bash
curl -fsSL https://claude.ai/install.sh | bash
```

```bash
claude auth login
```

The app has no login of its own and never reads or stores tokens. If Claude Code is missing or not signed in, it shows a guide at launch. **Sign in** runs the official `claude auth login`, which opens your browser.

blindchat always uses the Claude Code and login of the person running it. Everyone chats with their own account and usage limits.

`claude` is found even if the app doesn't inherit your shell's PATH: the app asks your login shell (`$SHELL -l -i -c 'command -v claude'`) and checks the usual places (`~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, `~/.claude/local` …). If yours is elsewhere, pick it under *Settings → Claude Code → Installation → Choose …*. *Automatic* goes back to searching.

### Choosing a model

Under *Settings → Model* you pick the model for the chat: **Default** (what Claude Code uses without its own setting), **Opus**, **Sonnet**, **Haiku**, **Fable**, or a full model name under *Custom …*. blindchat passes it as `claude --model`. The chat deliberately doesn't load your `settings.json`, so a model set there doesn't apply.

- A change applies from the next message. The history so far is sent to the new model.
- Which models work depends on your Claude account. If Claude Code doesn't know the model or you lack access, the message appears in the chat.

## Installation

### Homebrew

```bash
brew install --cask jonasonb/blindchat/blindchat
```

On first launch macOS blocks the app just like a download, because it is not notarized: follow steps 3 and 4 below once. Updates come from the app itself (see below); `brew upgrade` leaves it alone.

### Download

1. Download `BlindChat.zip` from [Releases](https://github.com/JonasonB/blindchat/releases/latest) and unzip it.
2. Drag `blindchat.app` into your *Applications* folder.
3. The app is not notarized by Apple, so on first launch macOS says “blindchat” Not Opened. Click **Done**, not “Move to Trash”.
4. Open *System Settings → Privacy & Security*, scroll down to **Security** and click **Open Anyway** next to “blindchat” was blocked. Confirm with your password or Touch ID and choose **Open Anyway** once more. The button only shows for about an hour after the launch attempt.

This is needed only once; later updates from within the app don't trigger it again. “Right-click → Open” no longer works from macOS 15 on.

Alternatively, remove the download quarantine in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/blindchat.app
```

### Internet access

Turn on **Internet access** under *Settings → Internet*. It is off by default.

- Claude then gets exactly two Claude Code tools: **WebSearch** and **WebFetch** (fetch a page). Files, terminal and every other tool stay blocked.
- Claude decides when a question needs a search and cites sources as links. While it searches, the chat shows “Searching the web …” or “Reading a web page …”.
- A change applies from the next message. Claude Code restarts for it and the history goes along.
- **Less private than without:** search terms go to the search service Anthropic uses, and fetched pages see a request. Claude Code refuses to fetch some sites.
- Even with internet access nothing from the chat or the fetched pages ends up on disk (checked with a canary word and the source URLs).

### Updates

blindchat checks GitHub for a newer version at launch and once a day. If there is one, the gear in the chat shows a gray dot, and Settings shows **Update** at the top with *Update now*.

- blindchat downloads `BlindChat.zip` from the latest release and compares its SHA-256 checksum with GitHub's.
- It then checks signature, bundle ID and version, replaces itself and restarts. The current chat is lost.
- If macOS runs blindchat from a protected temporary location (happens when the app was opened straight from “Downloads”), the update replaces the app at its real location. Up to version 1.7 the update failed there with “No write access”: quit blindchat, drag it into *Applications* and start it again.
- It only talks to `api.github.com` and downloads from `github.com`. Nothing from the chat is sent, and nothing is cached on disk.
- Turn the check off under *Settings → Update → Check automatically*.
- Because the download is ad-hoc signed, macOS may ask for screen recording again after an update.
- If the app sits somewhere without write access, update manually.

### Build it yourself

You need Xcode or the Command Line Tools (Swift 5.10+). The Live Activity is only built with a macOS 27 SDK.

```bash
git clone https://github.com/JonasonB/blindchat.git
```

```bash
cd blindchat && ./scripts/build-app.sh
```

```bash
cp -R build/blindchat.app /Applications/
```

```bash
open /Applications/blindchat.app
```

The script signs with your first “Apple Development” certificate if it finds one, otherwise ad hoc. With a fixed certificate, permissions survive rebuilds. Pick a certificate with `SIGN_IDENTITY="…" ./scripts/build-app.sh`.

## Usage

| Action | Default |
|---|---|
| Open/close chat (system-wide) | ⌥ Space or click the menu bar icon |
| New chat (discard everything) | ⌘N |
| Dictation on/off | ⌥S or microphone button |
| Screenshot, whole screen | ⌘B |
| Screenshot, area | ⌘R, then drag a rectangle (Esc cancels) |
| Close window (chat stays) | Esc or click outside |
| Settings | ⌘, or the gear, or right-click the menu bar icon |
| Send | ↩︎ or arrow button |
| New line | ⇧↩︎ or ⌥↩︎ |
| Copy answer | copy icon under the answer |
| Copy answer and return to the previous app | ⌘↩︎ or back arrow under the answer |
| Add attachment | ⌘V, drag a file into the window or onto the menu bar icon |
| Pin/unpin window | pin at the top |
| Edit last question | ↑ in the empty input field, then edit and ↩︎ (✕ cancels) |
| Regenerate answer | circular arrow under the last answer |
| Stop answer | stop button |

**Attachments:** images (scaled down to 1568 px), PDFs up to 20 MB and text files up to 300 KB (source code, Markdown, CSV, JSON …). Three ways:

- **⌘V** in the chat: files from Finder or images from the clipboard become attachments. Plain text is pasted as usual.
- **Drag into the window:** handy with a pinned window.
- **Drag onto the menu bar icon:** on drop the chat opens with the attachment. Selected text dropped on the icon becomes a quote.

If you copy a file with ⌘C and open the chat within 8 seconds, it is attached too (like quotes). Attachments live only in memory; blindchat reads the files but never copies or stores them. Folders and apps can't be attached.

**Pin:** with the pin, the window stays open and in front even when you click into another app. You can move it freely and it stays put. Esc still closes it. blindchat always remembers the window size.

**Copy and return:** ⌘↩︎ (or the back arrow under an answer) copies the answer, closes the chat and brings back the app you opened it from. Paste there with ⌘V. Pasting automatically would need the Accessibility permission, which blindchat deliberately doesn't use.

**Tables** in answers are shown as tables; wide tables scroll sideways.

**Edit and regenerate:** ↑ in the empty input field brings back your last message with its quote and images. When sent, it replaces the old question and its answer. “Regenerate” asks the last question again. Claude Code restarts for it with the history up to that point and no longer knows the old answer.

**Open at login:** *Settings → General*. blindchat registers itself with macOS (`SMAppService`), no helper app. If macOS asks, allow it under *System Settings → General → Login Items*. Opening blindchat again while it runs (Finder, Spotlight) opens the chat.

**Changing shortcuts:** *Settings → Shortcuts* lists them all. Click a shortcut, press the new combination; click again to cancel. The arrow next to it resets to the default. If two actions share a shortcut, the app warns you. Without ⌘⌥⌃⇧ only Esc and F-keys are allowed, so normal typing isn't blocked. Only “Open chat” is system-wide, all others work while the chat is open.

**Dictation:** the first time, macOS asks for **Microphone** and **Speech Recognition**. Text appears live in the input field and is appended to what you've typed. Dictation ends with the same shortcut, the button, on send or when the window closes. Audio and text never leave your Mac and are not stored. blindchat picks the best recognition your Mac offers:

- **macOS 26 or later with Apple silicon:** Apple's new speech model (`SpeechTranscriber`, the one Notes and Voice Memos use), clearly better than classic dictation.
- **macOS 26 or later on Intel:** Apple's on-device dictation model (`DictationTranscriber`).
- **macOS 14 and 15:** classic macOS offline recognition (`requiresOnDeviceRecognition`). If it's missing for your language, turn on Dictation once under *System Settings → Keyboard* and macOS downloads it.

On macOS 26 the language model is downloaded by macOS the first time you dictate ("Downloading speech model").

On macOS 14 and 15, some Macs, often Intel Macs, can't recognize speech offline at all, or macOS claims they can but it fails. Only on those does *Settings → Dictation* show the switch **Recognize via Apple**, off by default. When on, the audio goes to Apple for transcription, not to Anthropic, and only if the Mac can't do it offline. If dictation fails, the reason appears in small text above the input field.

Claude Code has its own voice feature (`/voice`), but only in its interactive terminal interface, not in the command line mode blindchat uses.

**Selected text:** select text in any app, then right-click → **Services → Ask blindchat**. The chat opens with the text as a quote above the input field. It goes along with your next message; remove it with ✕ before that.

**In apps without a Services menu** such as Claude, VS Code, Slack and other Electron apps: copy the text with **⌘C** and press ⌥ Space or click the icon **within 8 seconds**. The text then appears as a quote.

- blindchat only notes *when* the clipboard changed and reads it only when the chat opens.
- Older content is never read, and each copy is used only once.
- Content that password managers mark as secret (`org.nspasteboard.ConcealedType`/`TransientType`) is ignored.
- Turn this off under *Settings → Selected Text*.

For a shortcut of your own: *System Settings → Keyboard → Keyboard Shortcuts → Services → Text → “Ask blindchat”*. If the entry doesn't show up in the Services menu, start blindchat once from `/Applications` and log out and back in, then macOS knows the service.

**Conflicts with the system-wide shortcut:** the app warns you when

- macOS already uses the shortcut (e.g. Spotlight)
- another app has claimed it exclusively
- an app is running that likes to use ⌥/⌘ Space itself (Claude Desktop, ChatGPT, Raycast, Alfred)

**Note:** the Claude desktop app uses ⌥ Space for its quick window by default. If both run, change the shortcut in one of them.

## Permissions

| Permission | For | Without it |
|---|---|---|
| **Screen & System Audio Recording** | ⌘B / ⌘R via ScreenCaptureKit | No screenshots |
| **Microphone** | Dictation | No dictation |
| **Speech Recognition** | Turning dictation into text, on your Mac by default | No dictation |

The global shortcut needs no permission (Carbon `RegisterEventHotKey`). Only the Claude Code process (with internet access also for search and fetching pages) and the GitHub update check go online. *Settings → Permissions* shows the status and takes you to the right place in System Settings. If you grant a permission in System Settings while blindchat is running, the app quits cleanly, restarts and opens the chat again, because some permissions only take effect after a restart. The current chat is lost.

The app needs **no Accessibility permission**. The app you select text in hands it over through the Services menu; blindchat doesn't read other apps. The app runs without the App Sandbox because it has to launch `claude`.

## How incognito works

- Chat history, quotes and images live only in the app's memory. Images are scaled to at most 1568 px and kept as PNG or JPEG in memory. Nothing is written.
- Each chat starts a Claude Code process in an **empty, private temp folder** (`$TMPDIR/BlindChat-<UUID>`, mode 0700). The folder is deleted on ⌘N, on quit and on the next launch. The process gets these options:

  ```
  claude -p --input-format stream-json --output-format stream-json --verbose
         --include-partial-messages --no-session-persistence --tools ""
         --strict-mcp-config --safe-mode --setting-sources "" --disable-slash-commands
         --system-prompt "<short chat prompt>"
  ```

  | Option | Effect |
  |---|---|
  | `--no-session-persistence` | the session is not written to disk |
  | `--tools ""` | no tools: no file access, no shell, no web. With internet access `--tools WebSearch,WebFetch --allowedTools WebSearch,WebFetch` instead |
  | `--strict-mcp-config` | no MCP servers from your configuration |
  | `--safe-mode` | none of your hooks, plugins, skills, CLAUDE.md, commands and agents; sign-in keeps working. `--bare` is not an option because it only works with an API key |
  | `--setting-sources ""` | no user, project or local `settings.json` |

  The app also sets `CLAUDE_CODE_SKIP_PROMPT_HISTORY`, `CLAUDE_CODE_DISABLE_AUTO_MEMORY`, `CLAUDE_CODE_DISABLE_FILE_CHECKPOINTING`, `CLAUDE_CODE_DISABLE_CLAUDE_MDS`, `DISABLE_TELEMETRY`, `DISABLE_ERROR_REPORTING` and `DISABLE_AUTOUPDATER`, and removes inherited `CLAUDE*` variables.
- Text and images go to Claude Code as stream-json on stdin; the answer is streamed and rendered as Markdown.
- Follow-up questions go to the same process, which keeps the history in memory. If the process ends unexpectedly or you stop an answer, the app sends the history along next time.
- The chat window is excluded from screen sharing (`sharingType = .none`). The app's own screenshots explicitly leave out its windows.

**What still gets written to disk:** at launch Claude Code updates its own bookkeeping:

- feature flag caches and counters in `~/.claude.json`, plus a rotating backup under `~/.claude/backups/`
- a counter of built-in plugins in `~/.claude/plugins/store/`

Chat content, images and the temp folder path are not in there. Check it yourself:

```bash
./scripts/disk-check.sh start
```

Then chat with a canary word, e.g. `CANARY-7Q3X9`, and afterwards:

```bash
./scripts/disk-check.sh check CANARY-7Q3X9
```

**Limits:** incognito here means nothing on your local disk. Messages of course go to Anthropic and are subject to your account's terms. macOS may page memory out to swap files; swap is encrypted on Apple silicon and T2 Macs.

## Live Activity

From macOS 27.3 a small Live Activity appears next to the ghost, symbols only:

| Shows | When |
|---|---|
| three running dots | Claude is answering, or you're selecting an area with ⌘R |
| checkmark | the answer arrived while the chat was closed |
| nothing | chat open and nothing running, after ⌘N or quitting |

- macOS only starts Live Activities while the app is in front, so the dots start when you send, not when you click away. For short answers they only flash briefly.
- The menu bar doesn't play symbol animations, so blindchat advances the dots itself about every 0.4 seconds.
- It never contains text from the chat; macOS manages Live Activities itself and may cache their content.
- The first click on it expands it; macOS handles that itself and doesn't pass the click to the app. A click on the expanded view opens the chat. The ghost or ⌥ Space is quicker.

Technically it's a WidgetKit extension (`blindchat.app/Contents/PlugIns/BlindChatWidgets.appex`, in the App Sandbox). `build-app.sh` only builds it with a macOS 27 SDK. On older systems it's simply missing.

## Why the Services menu?

Reading selected text automatically on the shortcut would need the Accessibility permission. From macOS 27 it's called “Bypass System and App Protections” and allows “controlling your entire Mac and all apps”. That's too much for a chat. With the Services menu, the app you select text in hands over only the selected text, and only when you trigger it.

## Project structure

```
Sources/BlindChat/
  AppDelegate.swift        app start, menu bar, window, shortcut, service, screenshots
  ChatModel.swift          chat state (memory only), message building, history
  ClaudeSession.swift      Claude Code process, stream-json in/out
  ClaudeCLI.swift          finding claude, sign-in status, clean environment
  ChatView.swift           SwiftUI interface
  Attachments.swift        images, PDFs, text files from files, clipboard, drag & drop
  Updater.swift            update check and self-update via GitHub releases
  LiveActivity.swift       Live Activity in the menu bar (status only)
  MarkdownView.swift       Markdown rendering
  ChatPanel.swift          floating window, forwards keys to shortcuts
  Dictation.swift          dictation with macOS speech recognition
  ModernDictation.swift    new on-device speech models from macOS 26
  PermissionWatcher.swift  restart after a permission is granted
  Localization.swift       English/German texts
  HotKey.swift             shortcut actions, global shortcut, conflict check
  GhostIcon.swift          menu bar icon (blindfolded ghost)
  ClipboardWatcher.swift   freshly copied content as a quote (for apps without Services)
  ScreenCapture.swift      ScreenCaptureKit and area selection
  SettingsView.swift       setup, sign-in, shortcuts, permissions
  DebugHook.swift          debug build only: test remote control
Widget/
  BlindChatWidgets.swift   WidgetKit extension for the Live Activity
  Shared.swift             copy of the attributes type (must match LiveActivity.swift)
Resources/
  de.lproj, en.lproj       localized system texts (permission dialogs, Services menu)
scripts/
  build-app.sh             builds and signs the .app (CONFIG=debug for the test build)
  disk-check.sh            checks that nothing from the chat lands on disk
Casks/
  blindchat.rb             Homebrew cask (copy of the tap's)
```

## License

MIT, see [LICENSE](LICENSE). blindchat is a private project and not an official Anthropic product. It only uses Claude Code's public command line; your Claude account's terms apply to its use.
