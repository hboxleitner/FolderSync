#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $(sw_vers -productVersion | cut -d. -f1) -lt 13 ]]; then echo 'macOS 13 oder neuer erforderlich.'; exit 1; fi
if ! xcode-select -p >/dev/null 2>&1; then
  echo 'Bitte zuerst Apple Command Line Tools installieren und danach dieses Skript erneut starten.'
  xcode-select --install || true
  exit 1
fi
source ./Build-Toolchain.sh
foldersync_select_toolchain
DEST="$HOME/Applications/FolderSync.app"
mkdir -p "$HOME/Applications"
if [[ -e "$DEST" ]]; then
  echo 'FolderSync aktualisieren? Einstellungen und Historie bleiben erhalten.'
  read -r -p 'Update installieren (j/N)? ' ANSWER
  [[ "$ANSWER" == j || "$ANSWER" == J ]] || exit 0
fi
BUILD=$(mktemp -d "$HOME/Applications/.foldersync-build.XXXXXX")
trap 'rm -rf "$BUILD"' EXIT
APP="$BUILD/FolderSync.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/Info.plist"
MACOSX_DEPLOYMENT_TARGET=13.0 xcrun --sdk macosx swiftc -sdk "$FOLDERSYNC_SDK" -swift-version 5 -O -import-objc-header Sources/MountBridge.h Sources/*.swift -o "$APP/Contents/MacOS/FolderSync" -framework SwiftUI -framework AppKit -framework CoreServices -framework ServiceManagement
codesign --force --sign - "$APP"
codesign --verify "$APP"
if pgrep -x FolderSync >/dev/null; then
  echo 'Bitte FolderSync über die Menüleiste beenden und dieses Skript erneut starten.'
  exit 1
fi
BACKUP=""
if [[ -e "$DEST" ]]; then
  BACKUP="$HOME/Applications/FolderSync-vorher-$(date +%Y%m%d-%H%M%S)-$$.app"
  mv "$DEST" "$BACKUP"
fi
if ! mv "$APP" "$DEST"; then
  if [[ -n "$BACKUP" ]]; then mv "$BACKUP" "$DEST"; fi
  exit 1
fi
# Only prune backups created by FolderSync, after the new app is installed.
# Retain the just-replaced app, or the newest valid backup on a fresh install.
shopt -s nullglob
KEEP="$BACKUP"
for OLD in "$HOME/Applications"/FolderSync-vorher-*.app; do
  [[ -d "$OLD" && ! -L "$OLD" ]] || continue
  NAME=${OLD##*/}
  [[ "$NAME" =~ ^FolderSync-vorher-[0-9]{8}-[0-9]{6}-[0-9]+\.app$ ]] || continue
  ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$OLD/Contents/Info.plist" 2>/dev/null) || continue
  [[ "$ID" == local.foldersync.mac ]] || continue
  if [[ -z "$BACKUP" && ( -z "$KEEP" || "$OLD" > "$KEEP" ) ]]; then KEEP="$OLD"; fi
done
for OLD in "$HOME/Applications"/FolderSync-vorher-*.app; do
  [[ "$OLD" != "$KEEP" && -d "$OLD" && ! -L "$OLD" ]] || continue
  NAME=${OLD##*/}
  [[ "$NAME" =~ ^FolderSync-vorher-[0-9]{8}-[0-9]{6}-[0-9]+\.app$ ]] || continue
  ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$OLD/Contents/Info.plist" 2>/dev/null) || continue
  [[ "$ID" == local.foldersync.mac ]] || continue
  if ! rm -rf -- "$OLD"; then echo "Alte App-Sicherung konnte nicht entfernt werden: $OLD" >&2; fi
done
open "$DEST"
echo "FolderSync installiert: $DEST"
if [[ -n "$BACKUP" ]]; then echo "Vorherige App gesichert: $BACKUP"; fi
