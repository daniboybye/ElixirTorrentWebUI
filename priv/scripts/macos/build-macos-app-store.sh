#!/usr/bin/env bash
# Builds "ElixirTorrent", the sandboxed Mac App Store app. It is a product of
# its own: the DMG app (build-macos-dmg.sh) shares only the release and most of
# the launcher sources.
#
# MACOS_CODESIGN_IDENTITY picks the certificate; ad-hoc by default, which is
# enough to run it here but not to submit it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"

EXECUTABLE_NAME="ElixirTorrent"
STORE="$ROOT/priv/macos/app_store"
DIST="$ROOT/dist-app-store"
APP="$DIST/ElixirTorrent.app"
IDENTITY="${MACOS_CODESIGN_IDENTITY:--}"

mix_config() {
  mix run -e "IO.write(Mix.Project.config()[:$1])" --no-start --no-compile --no-deps-check 2>/dev/null
}
VERSION="$(mix_config version || echo 0.1.0)"
LOCKFILE="$(mix_config lockfile || echo mix.lock)"

# shellcheck source=priv/scripts/macos/common.sh
source "$ROOT/priv/scripts/macos/common.sh"
build_release

echo "==> Assembling ElixirTorrent.app…"
rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

PLIST="$APP/Contents/Info.plist"
cp "$STORE/Info.plist" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${VERSION}" "$PLIST"
MIN_MACOS="$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$PLIST")"

echo "==> Compiling launcher…"
compile_launcher "$APP/Contents/MacOS/${EXECUTABLE_NAME}" "$MIN_MACOS" \
  -D APP_STORE -framework WebKit "$ROOT"/priv/macos/src/*.swift "$STORE"/*.swift

# A sandboxed child may only inherit, so the release re-runs this copy instead
# of the main executable.
cp "$APP/Contents/MacOS/${EXECUTABLE_NAME}" "$APP/Contents/MacOS/ElixirTorrentHelper"

cp -R "$RELEASE" "$APP/Contents/Resources/rel"
for resource in AppIcon.icns TorrentDocument.icns Assets.car; do
  if [[ -f "$ROOT/priv/macos/$resource" ]]; then
    cp "$ROOT/priv/macos/$resource" "$APP/Contents/Resources/$resource"
  fi
done

REL="$APP/Contents/Resources/rel"
vendor_dylibs "$REL" "$IDENTITY"

echo "==> Writing third-party licenses…"
# Opened from the About window. The task only reads the release and the
# dependencies' sources, so it runs in dev.
OPENSSL_VERSION="$(brew list --versions openssl@3 2>/dev/null | awk '{print $2}' || true)"
MIX_ENV=dev mix licenses.third_party "$RELEASE/lib" \
  "$APP/Contents/Resources/THIRD-PARTY-LICENSES.txt" $OPENSSL_VERSION

REQUIRED_MACOS="$(required_macos "$APP")"
if [[ "$(printf '%s\n%s\n' "$MIN_MACOS" "$REQUIRED_MACOS" | sort -t. -k1,1n -k2,2n | tail -1)" != "$MIN_MACOS" ]]; then
  echo "error: a bundled binary needs macOS ${REQUIRED_MACOS}, Info.plist promises ${MIN_MACOS}" >&2
  exit 1
fi

echo "==> Signing…"
sign() {
  codesign --force --options runtime --sign "$IDENTITY" "$@"
}

while IFS= read -r file; do
  if [[ "$(file -b "$file")" != *executable* ]]; then
    sign "$file"
  elif [[ "$(basename "$file")" == beam.smp ]]; then
    sign --entitlements "$STORE/beam.entitlements" "$file"
  else
    sign --entitlements "$STORE/child.entitlements" "$file"
  fi
done < <(mach_o_files "$REL")

sign --entitlements "$STORE/child.entitlements" "$APP/Contents/MacOS/ElixirTorrentHelper"
sign --entitlements "$STORE/app.entitlements" "$APP"
codesign --verify --deep --strict "$APP"

echo "==> Done"
echo "    App: $APP"
