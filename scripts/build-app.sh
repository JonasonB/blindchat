#!/bin/zsh
# Baut blindchat.app (Release) nach ./build/blindchat.app.
# Optional: SIGN_IDENTITY="Name des Zertifikats" für eine stabile Signatur,
# damit macOS die Berechtigungen nach einem Neubau nicht erneut abfragt.
set -euo pipefail
cd "$(dirname "$0")/.."

# CONFIG=debug baut eine Testversion (mit Test-Fernsteuerung) nach build/debug/.
CONFIG="${CONFIG:-release}"
# Release als Universal-App (Apple-Chip und Intel), Debug nur für diesen Mac.
if [[ "$CONFIG" == "release" ]]; then ARCHS=(arm64 x86_64); else ARCHS=("$(uname -m)"); fi
ARCHFLAGS=(); for a in $ARCHS; do ARCHFLAGS+=(--arch "$a"); done
swift build -c "$CONFIG" "${ARCHFLAGS[@]}"
BIN="$(swift build -c "$CONFIG" "${ARCHFLAGS[@]}" --show-bin-path)/BlindChat"

if [[ "$CONFIG" == "release" ]]; then APP="build/blindchat.app"; else APP="build/debug/blindchat.app"; fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BlindChat"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/de.lproj Resources/en.lproj "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

# Live-Activity-Erweiterung (WidgetKit, ab macOS 27.3). SwiftPM kann keine .appex bauen,
# darum direkt mit swiftc. Gleicher Modulname wie die App, damit ActivityKit die Attribute zuordnet.
SDKVER="$(xcrun --sdk macosx --show-sdk-version)"
if [[ "${SDKVER%%.*}" -ge 27 ]]; then
  APPEX="$APP/Contents/PlugIns/BlindChatWidgets.appex"
  mkdir -p "$APPEX/Contents/MacOS"
  OPT="-O"; [[ "$CONFIG" == "debug" ]] && OPT="-Onone"
  # macOS 27 gibt es nur für Apple-Chips: die Erweiterung braucht kein Intel-Teil.
  SLICES=()
  for a in ${ARCHS:#x86_64}; do
    xcrun swiftc $OPT -parse-as-library -application-extension -Xlinker -application_extension \
        -Xlinker -e -Xlinker _NSExtensionMain -module-name BlindChat -target "$a-apple-macos27.3" \
        Widget/Shared.swift Widget/BlindChatWidgets.swift -o "build/BlindChatWidgets-$a"
    SLICES+=("build/BlindChatWidgets-$a")
  done
  lipo -create "${SLICES[@]}" -output "$APPEX/Contents/MacOS/BlindChatWidgets"
  rm -f "${SLICES[@]}"
  cp Resources/Widget-Info.plist "$APPEX/Contents/Info.plist"
else
  echo "Hinweis: SDK $SDKVER < 27 – Live Activity wird ausgelassen."
fi


# Ohne Vorgabe: erstes "Apple Development"-Zertifikat, sonst ad-hoc ("-").
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -p codesigning -v 2>/dev/null | awk '/Apple Development/ {print $2; exit}')}"
IDENTITY="${IDENTITY:--}"
echo "Signiere mit: $IDENTITY"
if [[ -d "$APP/Contents/PlugIns/BlindChatWidgets.appex" ]]; then
  codesign --force --options runtime --timestamp=none --entitlements Resources/Widget.entitlements \
      --sign "$IDENTITY" "$APP/Contents/PlugIns/BlindChatWidgets.appex"
fi
codesign --force --options runtime --timestamp=none --entitlements Resources/BlindChat.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --verbose=1 "$APP"
echo "Fertig: $(pwd)/$APP"
