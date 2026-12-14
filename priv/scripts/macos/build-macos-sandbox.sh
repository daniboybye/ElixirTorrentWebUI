#!/usr/bin/env bash
# Spike: turns the regular app bundle into an App-Sandboxed one for testing.
#   HARDENED=1   sign with the hardened runtime
#   ALLOW_JIT=0  drop com.apple.security.cs.allow-jit from the BEAM
#   SKIP_BUILD=1 re-sign the bundle left in dist/ by an earlier run
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"

IDENTITY="${MACOS_CODESIGN_IDENTITY:--}"
BASE="$ROOT/dist/ElixirTorrent Web.app"
APP="$ROOT/dist-sandbox/ElixirTorrent Sandbox.app"

if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
  "$ROOT/priv/scripts/macos/build-macos-dmg.sh"
fi

rm -rf "$ROOT/dist-sandbox"
mkdir -p "$ROOT/dist-sandbox"
cp -R "$BASE" "$APP"
REL="$APP/Contents/Resources/rel"

# A separate identity, so it lives beside the installed app.
PLIST="$APP/Contents/Info.plist"
pb() { /usr/libexec/PlistBuddy -c "$1" "$PLIST"; }
pb "Set :CFBundleIdentifier com.elixirtorrent.webui.sandbox"
pb "Set :CFBundleName ElixirTorrent Sandbox"
pb "Set :CFBundleDisplayName ElixirTorrent Sandbox"
pb "Delete :UTExportedTypeDeclarations"
pb "Delete :CFBundleURLTypes"
pb "Set :CFBundleDocumentTypes:0:LSHandlerRank Alternate"
pb "Set :CFBundleDocumentTypes:0:LSItemContentTypes:0 org.bittorrent.torrent"
pb "Delete :CFBundleDocumentTypes:0:LSItemContentTypes:1"
pb "Add :LSApplicationCategoryType string public.app-category.utilities"
pb "Add :NSAppTransportSecurity dict"
pb "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true"
pb "Add :LSEnvironment dict"
pb "Add :LSEnvironment:PORT string ${SANDBOX_PORT:-4010}"

# Every library must come from inside the bundle.
CRYPTO_DIR="$(echo "$REL"/lib/crypto-*/priv/lib)"
for nif in "$CRYPTO_DIR"/*.so; do
  dep="$(otool -L "$nif" | awk '/libcrypto/ {print $1}')"
  [[ -z "$dep" ]] && continue
  cp -f "$dep" "$CRYPTO_DIR/"
  chmod u+w "$CRYPTO_DIR/$(basename "$dep")"
  install_name_tool -id "@loader_path/$(basename "$dep")" "$CRYPTO_DIR/$(basename "$dep")"
  install_name_tool -change "$dep" "@loader_path/$(basename "$dep")" "$nif"
done

cp "$APP/Contents/MacOS/ElixirTorrentWebUI" "$APP/Contents/MacOS/ElixirTorrentHelper"

WORK="$ROOT/dist-sandbox/entitlements"
mkdir -p "$WORK"
entitlements() {
  local file="$1"
  shift
  plutil -create xml1 "$file"
  for key in "$@"; do
    /usr/libexec/PlistBuddy -c "Add :$key bool true" "$file" >/dev/null
  done
}

JIT=()
[[ "${ALLOW_JIT:-1}" == "1" ]] && JIT=(com.apple.security.cs.allow-jit)

entitlements "$WORK/child.plist" com.apple.security.app-sandbox com.apple.security.inherit
entitlements "$WORK/beam.plist" com.apple.security.app-sandbox com.apple.security.inherit ${JIT[@]+"${JIT[@]}"}
entitlements "$WORK/app.plist" \
  com.apple.security.app-sandbox \
  com.apple.security.network.client \
  com.apple.security.network.server \
  com.apple.security.files.user-selected.read-write \
  com.apple.security.files.downloads.read-write

RUNTIME=()
[[ "${HARDENED:-0}" == "1" ]] && RUNTIME=(--options runtime)

sign() {
  codesign --force --sign "$IDENTITY" ${RUNTIME[@]+"${RUNTIME[@]}"} "$@"
}

while IFS= read -r -d '' file; do
  kind="$(file -b "$file")"
  [[ "$kind" == *Mach-O* ]] || continue
  if [[ "$kind" == *executable* ]]; then
    case "$(basename "$file")" in
      beam.smp) sign --entitlements "$WORK/beam.plist" "$file" ;;
      *) sign --entitlements "$WORK/child.plist" "$file" ;;
    esac
  else
    sign "$file"
  fi
done < <(find "$REL" -type f -print0)

sign --entitlements "$WORK/child.plist" "$APP/Contents/MacOS/ElixirTorrentHelper"
sign --entitlements "$WORK/app.plist" "$APP"
codesign --verify --deep --strict "$APP"

echo "==> $APP"
