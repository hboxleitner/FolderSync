#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -s) == Darwin ]] || { echo 'macOS required'; exit 1; }
xcode-select -p >/dev/null
source ./Build-Toolchain.sh
foldersync_select_toolchain
ROOT="$PWD"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/staging/FolderSync.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ROOT/dist"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/"
for ARCH in arm64 x86_64; do
  xcrun --sdk macosx swiftc -sdk "$FOLDERSYNC_SDK" -swift-version 5 -O -target "$ARCH-apple-macos13.0" -import-objc-header Sources/MountBridge.h Sources/*.swift -o "$WORK/FolderSync-$ARCH" -framework SwiftUI -framework AppKit -framework CoreServices -framework ServiceManagement
done
xcrun lipo -create "$WORK/FolderSync-arm64" "$WORK/FolderSync-x86_64" -output "$APP/Contents/MacOS/FolderSync"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
ln -s /Applications "$WORK/staging/Applications"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
hdiutil create -ov -format UDZO -volname FolderSync -srcfolder "$WORK/staging" "$ROOT/dist/FolderSync-$VERSION.dmg"
(cd "$ROOT/dist" && shasum -a 256 "FolderSync-$VERSION.dmg" > "FolderSync-$VERSION.dmg.sha256")
echo "DMG: $ROOT/dist/FolderSync-$VERSION.dmg"
