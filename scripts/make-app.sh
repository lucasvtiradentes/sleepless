#!/usr/bin/env bash
# Builds Sleepless.app from a compiled binary, for make package and DMG creation.
#   scripts/make-app.sh <binary> <version> <output-dir>
set -euo pipefail

APP_BUNDLE="Sleepless.app"
APP_NAME="sleepless"
APP_LABEL="dev.lucasvtiradentes.sleepless"

fail() {
  printf "Error: %s\n" "$1" >&2
  exit 1
}

write_info_plist() {
  local plist_path="$1"
  local short_version="$2"

  cat > "$plist_path" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>$APP_LABEL</string>
  <key>CFBundleName</key>
  <string>Sleepless</string>
  <key>CFBundleDisplayName</key>
  <string>Sleepless</string>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleShortVersionString</key>
  <string>$short_version</string>
  <key>CFBundleVersion</key>
  <string>$short_version</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST
}

main() {
  [ "$#" -eq 3 ] || fail "Usage: scripts/make-app.sh <binary> <version> <output-dir>"
  local binary="$1"
  local version="$2"
  local output="$3"
  local script_dir icon app contents

  [ -f "$binary" ] || fail "No binary at $binary."
  script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
  icon="$script_dir/../Resources/AppIcon.icns"
  app="$output/$APP_BUNDLE"
  contents="$app/Contents"

  rm -rf "$app"
  mkdir -p "$contents/MacOS" "$contents/Resources"
  cp "$binary" "$contents/MacOS/$APP_NAME"
  chmod +x "$contents/MacOS/$APP_NAME"
  [ ! -f "$icon" ] || cp "$icon" "$contents/Resources/AppIcon.icns"
  write_info_plist "$contents/Info.plist" "${version#v}"
  printf "APPL????" > "$contents/PkgInfo"
}

main "$@"
