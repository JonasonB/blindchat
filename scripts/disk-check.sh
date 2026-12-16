#!/bin/zsh
# Prüft, ob nach einem Testchat Inhalte auf der Festplatte gelandet sind.
#   ./scripts/disk-check.sh start            → Zeitmarke setzen
#   (Testchat führen, dabei das Prüfwort verwenden, z. B. KANARIE-7Q3X9)
#   ./scripts/disk-check.sh check KANARIE-7Q3X9
set -uo pipefail
setopt null_glob
MARK="${TMPDIR:-/tmp}/blindchat-diskcheck.mark"

case "${1:-}" in
start)
  touch "$MARK"; echo "Zeitmarke gesetzt: $MARK"; sleep 1 ;;
check)
  WORD="${2:?Prüfwort angeben}"
  [[ -f "$MARK" ]] || { echo "Erst 'start' ausführen."; exit 2; }
  echo "== Geänderte Dateien in ~/.claude und ~/.claude.json seit der Zeitmarke =="
  find ~/.claude ~/.claude.json -newer "$MARK" -type f 2>/dev/null | grep -v '/projects/.*blindchat/' || echo "(keine)"
  echo
  echo "== Neue Ordner in ~/.claude/projects seit der Zeitmarke =="
  find ~/.claude/projects -maxdepth 1 -newer "$MARK" -type d 2>/dev/null | grep -v 'blindchat$' | grep -v '^.*/projects$' || echo "(keine)"
  echo
  echo "== Suche nach dem Prüfwort '$WORD' =="
  # Bewusst ohne die Transkripte einer Claude-Code-Sitzung, die dieses Projekt bearbeitet (dort steht das Wort im Befehl).
  HITS=$(grep -rlsF -D skip --exclude-dir='*Documents-blindchat*' "$WORD" \
      ~/.claude ~/.claude.json \
      ~/Library/Preferences ~/Library/Caches ~/Library/Logs ~/Library/Saved\ Application\ State \
      ~/Library/HTTPStorages ~/Library/Application\ Support/local.blindchat.app \
      "${TMPDIR:-/tmp}" /tmp /private/var/tmp 2>/dev/null | grep -v "blindchat-diskcheck" )
  if [[ -z "$HITS" ]]; then echo "(nicht gefunden)"; else echo "$HITS"; fi
  echo
  echo "== Neue Bilddateien (png/jpg/heic) im Home-Ordner und in tmp seit der Zeitmarke =="
  find ~ "${TMPDIR:-/tmp}" -newer "$MARK" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.heic' \) \
      -not -path '*/Library/Containers/*' -not -path '*/Library/Group Containers/*' -not -path '*/.Trash/*' \
      -not -path '*/Documents/blindchat/*' 2>/dev/null | head -50 || true
  echo
  echo "== Übrig gebliebene BlindChat-Arbeitsordner =="
  LEFT=("${TMPDIR:-/tmp}"/BlindChat-*)
  if (( ${#LEFT} )); then printf '%s\n' "${LEFT[@]}"; else echo "(keine)"; fi
  ;;
*) echo "Aufruf: $0 start | check <Prüfwort>"; exit 2 ;;
esac
