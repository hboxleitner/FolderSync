# Shared by installer and DMG builder. Source from Bash, after cd to package root.
# Prefer the selected toolchain if it can actually compile SwiftUI State.
foldersync_probe() {
  local work sdk
  work=$(mktemp -d) || return 1
  cat > "$work/Probe.swift" <<'SWIFT'
import SwiftUI
struct Probe: View {
    @State private var count = 0
    var body: some View { Button("Test") { count += 1 } }
}
SWIFT
  if sdk=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null) && xcrun --sdk macosx swiftc -swift-version 5 -sdk "$sdk" -typecheck "$work/Probe.swift" > "$work/result" 2>&1; then
    rm -rf "$work"; return 0
  fi
  cat "$work/result" >&2 2>/dev/null || true
  rm -rf "$work"; return 1
}
foldersync_select_toolchain() {
  local candidate
  if foldersync_probe; then :
  else
    echo 'SwiftUI-Compilerprüfung fehlgeschlagen. Suche vollständiges Xcode …' >&2
    for candidate in /Applications/Xcode.app/Contents/Developer /Applications/Xcode*.app/Contents/Developer "$HOME"/Applications/Xcode*.app/Contents/Developer; do
      [[ -d "$candidate/Toolchains/XcodeDefault.xctoolchain" ]] || continue
      export DEVELOPER_DIR="$candidate"
      if foldersync_probe; then break; fi
    done
    if ! foldersync_probe; then
      echo 'Kein funktionierender SwiftUI-Compiler gefunden. Bitte vollständiges Xcode installieren und einmal öffnen (Lizenz/Komponenten). Danach erneut starten.' >&2
      echo 'Die vorhandene FolderSync-App wurde nicht verändert.' >&2
      return 1
    fi
  fi
  FOLDERSYNC_SDK=$(xcrun --sdk macosx --show-sdk-path) || return 1
  echo "SDK: $FOLDERSYNC_SDK"
  xcrun --sdk macosx swiftc --version
}
