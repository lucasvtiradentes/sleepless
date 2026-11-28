#!/usr/bin/env bash
# Creates a drag-to-Applications DMG from an .app bundle, with optional Developer ID signing.
#   scripts/make-dmg.sh <app-bundle> <volume-name> <output-dmg>
set -euo pipefail

STAGE=""

fail() {
  printf "Error: %s\n" "$1" >&2
  exit 1
}

cleanup() {
  [ -z "$STAGE" ] || rm -rf "$STAGE"
}

sign_app() {
  local app="$1"
  local identity="${SIGN_IDENTITY:-}"

  if [ -n "$identity" ] && [ "$identity" != "-" ]; then
    codesign --force --deep --options runtime --timestamp --sign "$identity" "$app"
  else
    codesign --force --deep --sign - "$app" >/dev/null 2>&1 || true
  fi
}

sign_dmg() {
  local dmg="$1"
  local identity="${SIGN_IDENTITY:-}"

  if [ -n "$identity" ] && [ "$identity" != "-" ]; then
    codesign --force --timestamp --sign "$identity" "$dmg"
  fi
}

main() {
  [ "$#" -eq 3 ] || fail "Usage: scripts/make-dmg.sh <app-bundle> <volume-name> <output-dmg>"
  local app="$1"
  local volume_name="$2"
  local output_dmg="$3"
  local app_name dmg_dir dmg_file

  [ -d "$app" ] || fail "No app bundle at $app."
  trap cleanup EXIT
  STAGE="$(mktemp -d)"
  app_name="$(basename "$app")"
  cp -R "$app" "$STAGE/$app_name"
  sign_app "$STAGE/$app_name"
  ln -s /Applications "$STAGE/Applications"

  rm -f "$output_dmg"
  hdiutil create \
    -volname "$volume_name" \
    -srcfolder "$STAGE" \
    -ov \
    -format UDZO \
    "$output_dmg" >/dev/null

  sign_dmg "$output_dmg"
  dmg_dir="$(dirname "$output_dmg")"
  dmg_file="$(basename "$output_dmg")"
  (cd "$dmg_dir" && shasum -a 256 "$dmg_file" > "$dmg_file.sha256")
}

main "$@"
