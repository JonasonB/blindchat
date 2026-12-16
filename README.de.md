# blindchat

[English](README.md) · **Deutsch**

Ein schneller Inkognito-Chat in der Menüleiste von macOS. Hinter dem Chat läuft dein lokal installiertes **Claude Code** mit deiner eigenen Anmeldung. Verlauf und Bilder liegen nur im Arbeitsspeicher.

- Öffnen per Klick auf das Menüleisten-Symbol (ein Geist mit Augenbinde) oder mit **⌥ Leertaste** (änderbar). Das Fenster erscheint direkt unter dem Symbol.
- Markierter Text kommt als Zitat in den Chat, über das Dienste-Menü oder per ⌘C kurz vor dem Öffnen. Dafür braucht die App keine Sonderberechtigung.
- **⌘B** fotografiert den ganzen Bildschirm, **⌘R** einen Bereich. Das Chatfenster ist dabei nicht im Bild.
- **Diktieren** mit dem Mikrofon-Knopf neben Senden oder **⌥S**. Die Spracherkennung läuft nur auf dem Mac.
- **Esc** oder ein Klick neben das Fenster schließt es, der Chat bleibt bis zum Beenden. **⌘N** verwirft alles.
- **Anhänge:** Bilder, PDFs und Textdateien per ⌘V, ins Fenster ziehen oder aufs Menüleisten-Symbol ziehen.
- **Anheften:** Die Stecknadel hält das Fenster offen, auch wenn du daneben klickst.
- **Kopieren und zurück:** ⌘↩︎ kopiert die letzte Antwort und holt die App nach vorn, aus der du kamst.
- Alle Tastenkürzel stehen in den Einstellungen und lassen sich dort ändern.
- **Internetzugriff** auf Wunsch: Claude sucht im Web und liest Seiten, mit Quellen als Links. Standardmäßig aus.
- Unter jeder Antwort kopiert ein Knopf die Antwort in die Zwischenablage.
- Die Oberfläche ist deutsch oder englisch, je nach Sprache von macOS.
- Ab macOS 27.3 zeigt eine **Live Activity** neben dem Geist laufende Punkte, solange Claude antwortet oder du einen Bereich auswählst, und einen Haken, wenn die Antwort bei geschlossenem Chat ankommt.

## Voraussetzungen

- macOS 14 (Sonoma) oder neuer, auf Macs mit Apple-Chip und mit Intel-Prozessor (Universal-App). Die Live Activity gibt es ab macOS 27.3, also nur auf Apple-Chip-Macs.
- Ein eigenes Claude-Konto und Claude Code, installiert und angemeldet:

```bash
curl -fsSL https://claude.ai/install.sh | bash
```

```bash
claude auth login
```

Die App hat keinen eigenen Login und liest oder speichert keine Tokens. Ist Claude Code nicht installiert oder nicht angemeldet, zeigt sie beim Start eine Anleitung. Mit **Anmelden** startet sie den offiziellen `claude auth login` und öffnet dafür deinen Browser.

blindchat nutzt immer das Claude Code und den Login der Person, die die App startet. Jede Nutzerin und jeder Nutzer chattet also mit dem eigenen Konto und Kontingent.

`claude` wird auch gefunden, wenn die App nicht den PATH deiner Shell erbt. Die App fragt dazu deine Login-Shell (`$SHELL -l -i -c 'command -v claude'`) und prüft die üblichen Orte (`~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, `~/.claude/local` …). Liegt deine Installation woanders, wähle sie unter *Einstellungen → Claude Code → Installation → Wählen …*. Mit *Automatisch* sucht die App wieder selbst.

### Modell wählen

Unter *Einstellungen → Modell* wählst du, mit welchem Modell der Chat läuft: **Standard** (was Claude Code ohne eigene Einstellung nimmt), **Opus**, **Sonnet**, **Haiku**, **Fable** oder unter *Eigenes …* einen vollen Modellnamen. blindchat übergibt die Wahl als `claude --model`. Deine eigene `settings.json` lädt der Chat absichtlich nicht, darum gilt ein dort eingestelltes Modell hier nicht.

- Ein Wechsel gilt ab der nächsten Nachricht. Der bisherige Verlauf wird an das neue Modell mitgeschickt.
- Welche Modelle gehen, hängt von deinem Claude-Konto ab. Kennt Claude Code das Modell nicht oder fehlt der Zugang, erscheint die Meldung im Chat.

## Installation

### Homebrew

```bash
brew install --cask jonasonb/blindchat/blindchat
```

Beim ersten Start blockiert macOS die App wie einen Download, weil sie nicht notarisiert ist: einmal die Schritte 3 und 4 unten befolgen. Updates kommen aus der App selbst (siehe unten), `brew upgrade` lässt sie in Ruhe.

### Fertige App herunterladen

1. Unter [Releases](https://github.com/JonasonB/blindchat/releases/latest) `BlindChat.zip` laden und entpacken.
2. `blindchat.app` in den Ordner *Programme* ziehen.
3. Die App ist nicht von Apple beglaubigt (notarisiert). macOS meldet deshalb beim ersten Start „blindchat“ nicht geöffnet. Klick dort auf **Fertig**, nicht auf „In den Papierkorb legen“.
4. *Systemeinstellungen → Datenschutz & Sicherheit* öffnen, nach unten zu **Sicherheit** scrollen und bei „blindchat“ wurde blockiert auf **Trotzdem öffnen** klicken. Mit Passwort oder Touch ID bestätigen und im nächsten Dialog noch einmal **Trotzdem öffnen** wählen. Der Knopf erscheint nur etwa eine Stunde nach dem Startversuch.

Das ist nur einmal nötig, spätere Updates aus der App heraus lösen die Sperre nicht mehr aus. „Rechtsklick → Öffnen“ reicht ab macOS 15 nicht mehr.

Alternativ entfernst du die Download-Markierung im Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/blindchat.app
```

### Internetzugriff

Unter *Einstellungen → Internet* schaltest du **Internetzugriff** ein. Standardmäßig ist er aus.

- Claude bekommt dann genau zwei Werkzeuge von Claude Code: **WebSearch** (Websuche) und **WebFetch** (Seite abrufen). Dateien, Terminal und alle anderen Werkzeuge bleiben gesperrt.
- Claude entscheidet selbst, wann eine Frage eine Suche braucht, und nennt die Quellen als Links. Solange es sucht, steht „Sucht im Web …“ bzw. „Liest eine Webseite …“ im Chat.
- Der Wechsel gilt ab der nächsten Nachricht. Claude Code startet dafür neu, der Verlauf geht mit.
- **Weniger privat als ohne:** Suchbegriffe gehen an den Suchdienst, den Anthropic nutzt, und aufgerufene Seiten sehen eine Anfrage. Manche Seiten lässt Claude Code nicht abrufen.
- Auf der Festplatte landet auch mit Internetzugriff nichts aus dem Chat oder von den abgerufenen Seiten (geprüft mit Prüfwort und Quellen-URLs).

### Updates

blindchat sucht beim Start und einmal täglich auf GitHub nach einer neueren Version. Gibt es eine, zeigt das Zahnrad im Chat einen grauen Punkt, und in den Einstellungen steht oben **Update** mit *Jetzt aktualisieren*.

- Startet macOS blindchat aus einem geschützten Zwischenordner (passiert, wenn die App direkt aus „Downloads“ geöffnet wurde), ersetzt das Update die App an ihrem echten Ort. Bis Version 1.7 brach das Update dort mit „Kein Schreibrecht“ ab: dann blindchat beenden, in den Ordner *Programme* ziehen und neu starten.
- blindchat lädt `BlindChat.zip` aus dem neuesten Release und vergleicht die SHA-256-Prüfsumme mit der von GitHub.
- Danach prüft die App Signatur, Bundle-ID und Version, ersetzt sich selbst und startet neu. Der laufende Chat geht dabei verloren.
- Dabei fragt die App nur `api.github.com` an und lädt von `github.com`. Aus dem Chat wird nichts übertragen. Die Verbindung ist flüchtig, ohne Cache auf der Festplatte.
- Ausschalten kannst du die Suche in *Einstellungen → Update → Automatisch suchen*.
- Weil die Download-Version ad hoc signiert ist, fragt macOS nach einem Update eventuell erneut nach der Bildschirmaufnahme.
- Liegt die App an einem Ort ohne Schreibrecht, lade das Update von Hand.

### Selbst bauen

Dafür brauchst du Xcode bzw. die Command Line Tools (Swift 5.10+). Die Live Activity wird nur mit einem macOS-27-SDK gebaut.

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

Das Skript signiert mit deinem ersten „Apple Development“-Zertifikat, wenn es eins findet, sonst ad hoc. Mit einem festen Zertifikat bleiben die Berechtigungen nach einem Neubau erhalten. Ein bestimmtes Zertifikat wählst du mit `SIGN_IDENTITY="…" ./scripts/build-app.sh`.

Automatisch beim Anmelden starten: *Systemeinstellungen → Allgemein → Anmeldeobjekte → „+“ → blindchat*.

## Bedienung

| Aktion | Standard |
|---|---|
| Chat öffnen/schließen (systemweit) | ⌥ Leertaste oder Klick aufs Menüleisten-Symbol |
| Neuer Chat (alles verwerfen) | ⌘N |
| Diktieren an/aus | ⌥S oder Mikrofon-Knopf |
| Bildschirmfoto, ganzer Bildschirm | ⌘B |
| Bildschirmfoto, Bereich | ⌘R, dann Rechteck aufziehen (Esc bricht ab) |
| Fenster schließen (Chat bleibt) | Esc oder Klick daneben |
| Einstellungen | ⌘, oder Zahnrad bzw. Rechtsklick aufs Menüleisten-Symbol |
| Senden | ↩︎ oder Pfeil-Knopf |
| Neue Zeile | ⇧↩︎ oder ⌥↩︎ |
| Antwort kopieren | Kopier-Symbol unter der Antwort |
| Antwort kopieren und zurück zur vorherigen App | ⌘↩︎ oder Pfeil-zurück unter der Antwort |
| Anhang hinzufügen | ⌘V, Datei ins Fenster oder aufs Menüleisten-Symbol ziehen |
| Fenster anheften/lösen | Stecknadel oben |
| Letzte Frage bearbeiten | ↑ im leeren Eingabefeld, dann ändern und ↩︎ (✕ bricht ab) |
| Antwort neu generieren | Pfeil-Kreis unter der letzten Antwort |
| Antwort abbrechen | Stopp-Knopf |

**Anhänge:** Bilder (werden auf 1568 px verkleinert), PDFs bis 20 MB und Textdateien bis 300 KB (Quelltext, Markdown, CSV, JSON …). Drei Wege:

- **⌘V** im Chat: Dateien aus dem Finder oder Bilder aus der Zwischenablage werden Anhang. Reiner Text wird wie gewohnt eingefügt.
- **Ins Fenster ziehen:** besonders praktisch bei angeheftetem Fenster.
- **Aufs Menüleisten-Symbol ziehen:** Beim Loslassen öffnet sich der Chat mit dem Anhang. Markierten Text aufs Symbol gezogen wird zum Zitat.

Kopierst du eine Datei mit ⌘C und öffnest den Chat innerhalb von 8 Sekunden, wird sie ebenfalls angehängt (wie beim Zitat). Anhänge liegen nur im Arbeitsspeicher; blindchat liest die Dateien, kopiert oder speichert sie nicht. Ordner und Programme lassen sich nicht anhängen.

**Anheften:** Mit der Stecknadel oben bleibt das Fenster offen und vorne, auch wenn du in eine andere App klickst. Du kannst es dann frei verschieben, es bleibt an seinem Platz. Esc schließt es trotzdem. Die Fenstergröße merkt sich blindchat immer.

**Kopieren und zurück:** ⌘↩︎ (oder der Pfeil zurück unter einer Antwort) kopiert die Antwort, schließt den Chat und holt die App nach vorn, aus der du ihn geöffnet hast. Dort fügst du mit ⌘V ein. Automatisch einfügen ginge nur mit der Bedienungshilfen-Berechtigung, die blindchat bewusst nicht nutzt.

**Tabellen** in Antworten werden als Tabelle dargestellt; breite Tabellen scrollen seitlich.

**Bearbeiten und neu generieren:** ↑ im leeren Eingabefeld holt deine letzte Nachricht samt Zitat und Bildern zurück. Beim Senden ersetzt sie die alte Frage und deren Antwort. „Neu generieren“ stellt die letzte Frage noch einmal. Claude Code startet dafür neu und bekommt den Verlauf bis davor, die alte Antwort kennt es danach nicht mehr.

**Beim Anmelden starten:** *Einstellungen → Allgemein*. blindchat trägt sich dafür selbst bei macOS ein (`SMAppService`), ohne Hilfsprogramm. Fragt macOS nach, erlaubst du es unter *Systemeinstellungen → Allgemein → Anmeldeobjekte*. Öffnest du blindchat erneut, während es läuft (Finder, Spotlight), geht der Chat auf.

**Tastenkürzel ändern:** *Einstellungen → Tastenkürzel* listet alle Kürzel. Kürzel anklicken, neue Kombination drücken, nochmal klicken bricht ab. Der Pfeil daneben setzt auf den Standard zurück. Belegst du zwei Aktionen gleich, zeigt die App einen Hinweis. Ohne ⌘⌥⌃⇧ sind nur Esc und F-Tasten erlaubt, damit normales Tippen nicht blockiert wird. Nur „Chat öffnen“ gilt systemweit, alle anderen nur bei offenem Chat.

**Diktieren:** Beim ersten Mal fragt macOS nach **Mikrofon** und **Spracherkennung**. Der Text erscheint live im Eingabefeld und wird an schon Geschriebenes angehängt. Beendet wird das Diktat mit demselben Kürzel, dem Knopf, beim Senden oder beim Schließen des Fensters. Ton und Text verlassen den Mac nicht und werden nicht gespeichert. blindchat nimmt die beste Erkennung, die dein Mac bietet:

- **Ab macOS 26 mit Apple-Chip:** Apples neues Sprachmodell (`SpeechTranscriber`, dasselbe wie in Notizen und Sprachmemos), deutlich besser als das klassische Diktat.
- **Ab macOS 26 auf Intel:** Apples Diktatmodell auf dem Mac (`DictationTranscriber`).
- **macOS 14 und 15:** die klassische Offline-Erkennung von macOS (`requiresOnDeviceRecognition`). Fehlt sie für deine Sprache, aktiviere einmal das Diktat unter *Systemeinstellungen → Tastatur*, dann lädt macOS sie.

Ab macOS 26 lädt macOS das Sprachmodell beim ersten Diktat einmalig herunter („Lade Sprachmodell“).

Unter macOS 14 und 15 können manche Macs, oft Intel-Macs, gar nicht offline erkennen, oder macOS meldet die Erkennung als verfügbar, sie klappt aber nicht. Nur auf solchen Macs erscheint unter *Einstellungen → Diktat* der Schalter **Über Apple erkennen**, standardmäßig aus. Ist er an, geht der Ton zur Umwandlung an Apple, nicht an Anthropic, und nur dann, wenn der Mac nicht offline erkennen kann. Klappt das Diktat nicht, steht der Grund klein über dem Eingabefeld.

Claude Code hat zwar eine eigene Sprachfunktion (`/voice`), die gibt es aber nur in der interaktiven Oberfläche im Terminal und nicht über die Kommandozeile, die blindchat nutzt.

**Markierter Text:** Markiere Text in einer beliebigen App, dann Rechtsklick → **Dienste → In blindchat fragen**. Der Chat öffnet sich, und der Text steht als Zitat über dem Eingabefeld. Er geht mit der nächsten Nachricht mit, mit ✕ entfernst du ihn vorher.

**In Apps ohne Dienste-Menü** wie Claude, VS Code, Slack und anderen Electron-Apps: Text mit **⌘C** kopieren und **innerhalb von 8 Sekunden** ⌥ Leertaste drücken oder aufs Symbol klicken. Dann erscheint der Text als Zitat. Dabei gilt:

- blindchat merkt sich nur, *wann* sich die Zwischenablage geändert hat, und liest den Inhalt erst beim Öffnen.
- Ältere Inhalte liest die App nie, jede Kopie wird nur einmal übernommen.
- Was Passwortmanager als geheim markieren (`org.nspasteboard.ConcealedType`/`TransientType`), übernimmt die App nicht.
- Ausschalten kannst du das in *Einstellungen → Markierter Text*.

Für ein eigenes Tastenkürzel: *Systemeinstellungen → Tastatur → Tastaturkurzbefehle → Dienste → Text → „In blindchat fragen“*. Erscheint der Eintrag nicht im Dienste-Menü, starte blindchat einmal aus `/Applications` und melde dich ab und wieder an. Dann kennt macOS den Dienst.

**Konflikte beim systemweiten Kürzel:** Die App warnt in drei Fällen:

- macOS nutzt das Kürzel bereits (z. B. Spotlight)
- eine andere App hat es exklusiv belegt
- eine App läuft, die ⌥/⌘ Leertaste gern selbst nutzt (Claude Desktop, ChatGPT, Raycast, Alfred)

**Hinweis:** Die Claude-Desktop-App nutzt ⌥ Leertaste standardmäßig für ihr Schnellfenster. Wenn beide laufen, ändere das Kürzel in einer der beiden Apps.

## Berechtigungen

| Berechtigung | Wofür | Ohne sie |
|---|---|---|
| **Bildschirm- & Systemaudioaufnahme** | ⌘B / ⌘R über ScreenCaptureKit | Keine Bildschirmfotos |
| **Mikrofon** | Diktieren | Kein Diktat |
| **Spracherkennung** | Diktiertes in Text umwandeln, standardmäßig nur auf dem Mac | Kein Diktat |

Für den globalen Shortcut braucht es keine Berechtigung (Carbon `RegisterEventHotKey`). Ins Netz gehen nur der Claude-Code-Prozess (bei Internetzugriff auch für Suche und Seitenabruf) und die Update-Suche bei GitHub. In *Einstellungen → Berechtigungen* siehst du den Status und kommst direkt zur passenden Stelle in den Systemeinstellungen. Erteilst du eine Berechtigung in den Systemeinstellungen, während blindchat läuft, beendet sich die App sauber, startet neu und öffnet den Chat wieder. Manche Rechte greifen erst nach einem Neustart. Der laufende Chat geht dabei verloren.

Die App braucht **keine Bedienungshilfen-Berechtigung**. Markierten Text gibt dir die jeweilige App über das Dienste-Menü selbst, blindchat liest keine anderen Apps aus. Die App läuft ohne App-Sandbox, weil sie `claude` starten muss.

## So funktioniert Inkognito

- Chatverlauf, Zitate und Bilder liegen nur im Arbeitsspeicher der App. Bilder werden auf höchstens 1568 px verkleinert und als PNG bzw. JPEG im Speicher gehalten. Es wird nichts geschrieben.
- Pro Chat startet ein Claude-Code-Prozess in einem **leeren, privaten Temp-Ordner** (`$TMPDIR/BlindChat-<UUID>`, Rechte 0700). Der Ordner wird bei ⌘N, beim Beenden und beim nächsten Start gelöscht. Der Prozess bekommt diese Optionen:

  ```
  claude -p --input-format stream-json --output-format stream-json --verbose
         --include-partial-messages --no-session-persistence --tools ""
         --strict-mcp-config --safe-mode --setting-sources "" --disable-slash-commands
         --system-prompt "<kurzer Chat-Prompt>"
  ```

  | Option | Wirkung |
  |---|---|
  | `--no-session-persistence` | Sitzung wird nicht auf die Festplatte geschrieben |
  | `--tools ""` | keine Werkzeuge: kein Dateizugriff, keine Shell, kein Web. Mit Internetzugriff stattdessen `--tools WebSearch,WebFetch --allowedTools WebSearch,WebFetch` |
  | `--strict-mcp-config` | keine MCP-Server aus deiner Konfiguration |
  | `--safe-mode` | keine eigenen Hooks, Plugins, Skills, CLAUDE.md, Befehle und Agents; die Anmeldung funktioniert weiter. `--bare` scheidet aus, weil es nur mit API-Key läuft |
  | `--setting-sources ""` | keine `settings.json` von Nutzer, Projekt oder lokal |

  Zusätzlich setzt die App `CLAUDE_CODE_SKIP_PROMPT_HISTORY`, `CLAUDE_CODE_DISABLE_AUTO_MEMORY`, `CLAUDE_CODE_DISABLE_FILE_CHECKPOINTING`, `CLAUDE_CODE_DISABLE_CLAUDE_MDS`, `DISABLE_TELEMETRY`, `DISABLE_ERROR_REPORTING` und `DISABLE_AUTOUPDATER`. Geerbte `CLAUDE*`-Variablen entfernt sie.
- Text und Bilder gehen als stream-json über stdin an Claude Code, die Antwort wird gestreamt und als Markdown angezeigt.
- Folgefragen gehen an denselben Prozess, der den Verlauf im Speicher hält. Endet der Prozess unerwartet oder brichst du eine Antwort ab, schickt die App beim nächsten Mal den bisherigen Verlauf mit.
- Das Chatfenster ist von Bildschirmfreigaben ausgenommen (`sharingType = .none`). Eigene Screenshots schließen die Fenster der App ausdrücklich aus.

**Was trotzdem auf die Festplatte kommt:** Claude Code aktualisiert beim Start seine eigenen Verwaltungsdaten:

- in `~/.claude.json` Feature-Flag-Caches und Zähler, plus eine rotierende Sicherung unter `~/.claude/backups/`
- in `~/.claude/plugins/store/` einen Zähler der fest eingebauten Plugins

Chat-Inhalte, Bilder und der Pfad des Temp-Ordners stehen darin nicht. Du kannst das selbst prüfen:

```bash
./scripts/disk-check.sh start
```

Dann einen Chat mit einem Prüfwort führen, z. B. `KANARIE-7Q3X9`, und danach:

```bash
./scripts/disk-check.sh check KANARIE-7Q3X9
```

**Grenzen:** Inkognito heißt hier: nichts auf der lokalen Festplatte. Die Nachrichten gehen natürlich an Anthropic und unterliegen den Bedingungen deines Kontos. macOS kann Arbeitsspeicher in Swap-Dateien auslagern. Swap ist auf Apple-Silicon- und T2-Macs verschlüsselt.

## Live Activity

Ab macOS 27.3 erscheint neben dem Geist eine kleine Live Activity, nur mit Symbolen:

| Anzeige | Wann |
|---|---|
| drei laufende Punkte | Claude antwortet, oder du wählst mit ⌘R einen Bereich aus |
| Haken | die Antwort ist da, während der Chat zu ist |
| nichts | Chat offen und nichts in Arbeit, nach ⌘N oder Beenden |

- macOS startet Live Activities nur, solange die App im Vordergrund ist. Deshalb beginnen die Punkte schon beim Senden und nicht erst beim Rausklicken. Bei kurzen Antworten erscheinen sie nur kurz.
- Die Menüleiste spielt Symbol-Animationen nicht ab. Darum schaltet blindchat die Punkte selbst weiter, etwa alle 0,4 Sekunden.
- Die Anzeige enthält nie Text aus dem Chat. macOS verwaltet Live Activities selbst und kann ihren Inhalt zwischenspeichern.
- Der erste Klick auf die Anzeige klappt sie auf, das macht macOS selbst und gibt den Klick nicht an die App weiter. Ein Klick auf die aufgeklappte Ansicht öffnet den Chat. Schneller geht es über den Geist oder ⌥ Leertaste.

Technisch ist das eine WidgetKit-Erweiterung (`blindchat.app/Contents/PlugIns/BlindChatWidgets.appex`, in der App-Sandbox). `build-app.sh` baut sie nur mit einem macOS-27-SDK. Auf älteren Systemen fehlt die Anzeige einfach.

## Warum das Dienste-Menü?

Text automatisch beim Shortcut auszulesen, ginge nur mit der Bedienungshilfen-Berechtigung. Ab macOS 27 heißt sie „Umgehen von Schutzfunktionen für System und Apps“ und erlaubt, „den gesamten Mac und alle Apps zu steuern“. Das ist für einen Chat zu viel. Beim Dienste-Menü übergibt die App, in der du markierst, nur den markierten Text, und nur wenn du es auslöst.

## Projektstruktur

```
Sources/BlindChat/
  AppDelegate.swift      App-Start, Menüleiste, Fenster, Shortcut, Dienst, Screenshots
  ChatModel.swift        Chat-Zustand (nur RAM), Nachrichtenaufbau, Verlauf
  ClaudeSession.swift    Claude-Code-Prozess, stream-json ein/aus
  ClaudeCLI.swift        claude finden, Anmeldestatus, saubere Umgebung
  ChatView.swift         SwiftUI-Oberfläche
  Attachments.swift      Bilder, PDFs, Textdateien aus Dateien, Zwischenablage, Drag & Drop
  Updater.swift          Update-Suche und Selbst-Update über GitHub-Releases
  LiveActivity.swift     Live Activity in der Menüleiste (nur Status)
  MarkdownView.swift     Markdown-Darstellung
  ChatPanel.swift        schwebendes Fenster, leitet Tasten an die Kürzel weiter
  Dictation.swift        Diktat mit Spracherkennung von macOS
  ModernDictation.swift  neue Sprachmodelle auf dem Mac ab macOS 26
  PermissionWatcher.swift Neustart nach erteilter Berechtigung
  Localization.swift     deutsche und englische Texte
  HotKey.swift           Kürzel-Aktionen, globales Tastenkürzel, Konfliktprüfung
  GhostIcon.swift        Menüleisten-Symbol (Geist mit Augenbinde)
  ClipboardWatcher.swift frisch Kopiertes als Zitat (für Apps ohne Dienste-Menü)
  ScreenCapture.swift    ScreenCaptureKit und Bereichsauswahl
  SettingsView.swift     Einrichtung, Anmeldung, Shortcut, Berechtigungen
  DebugHook.swift        nur im Debug-Build: Test-Fernsteuerung
Widget/
  BlindChatWidgets.swift WidgetKit-Erweiterung für die Live Activity
  Shared.swift           Kopie des Attribut-Typs (muss zu LiveActivity.swift passen)
scripts/
  build-app.sh           baut und signiert die .app (CONFIG=debug für die Testversion)
  disk-check.sh          prüft, dass nichts vom Chat auf der Festplatte landet
```

## Lizenz

MIT, siehe [LICENSE](LICENSE). blindchat ist ein privates Projekt und kein offizielles Produkt von Anthropic. Es nutzt nur die öffentliche Kommandozeile von Claude Code; für deren Nutzung gelten die Bedingungen deines Claude-Kontos.
