#!/usr/bin/env bash
# Builds "ElixirTorrent", the sandboxed Mac App Store app. It is a product of
# its own: the DMG app (build-macos-dmg.sh) shares only the release and most of
# the launcher sources.
#
# MACOS_CODESIGN_IDENTITY picks the certificate; by default the first "Apple
# Development" one in the keychain, which is enough to run it here but not to
# submit it. Ad-hoc ("-") does not work: the sandboxed runtime validates
# libraries, so a signature without a Team ID keeps Erlang from loading its
# NIFs (crypto, asn1) and the window stays blank. For App Store Connect also set
# (see .github/workflows/release-app-store.yml):
#   MAS_PROVISIONING_PROFILE  path of the Mac App Store profile
#   MAS_INSTALLER_IDENTITY    installer certificate; produces a signed .pkg
#   MAS_BUILD_NUMBER          CFBundleVersion, higher on every upload
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"

EXECUTABLE_NAME="ElixirTorrent"
STORE="$ROOT/priv/macos/app_store"
DIST="$ROOT/dist-app-store"
APP="$DIST/ElixirTorrent.app"
IDENTITY="${MACOS_CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null |
  sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -n 1 || true)}"
if [[ -z "$IDENTITY" || "$IDENTITY" == "-" ]]; then
  echo "error: no Apple Development certificate; set MACOS_CODESIGN_IDENTITY (ad-hoc builds start blank)" >&2
  exit 1
fi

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
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${MAS_BUILD_NUMBER:-$VERSION}" "$PLIST"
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

cp "$STORE/PrivacyInfo.xcprivacy" "$APP/Contents/Resources/PrivacyInfo.xcprivacy"

REL="$APP/Contents/Resources/rel"

echo "==> Removing programs the app never runs…"
# It starts through erl, erlexec and beam.smp, resolves names with inet_gethost
# and spawns through erl_child_setup. The rest are developer and daemon tools.
for program in "$REL"/erts-*/bin/*; do
  case "$(basename "$program")" in
    erl | erlexec | beam.smp | erl_child_setup | inet_gethost) ;;
    *) rm "$program" ;;
  esac
done
rm -f "$REL"/lib/crypto-*/priv/lib/otp_test_engine.so
# Build scripts and launcher sources for both platforms, which the release only
# carries because they live in priv/.
for folder in macos scripts windows; do
  rm -rf "$REL"/lib/elixir_torrent_web_ui-*/priv/"$folder"
done
find "$REL" -name '*.bat' -delete
vendor_dylibs "$REL" "$IDENTITY"

echo "==> Writing third-party licenses…"
# Opened from the About window. The task only reads the release and the
# dependencies' sources, so it runs in dev.
# Erlang is asked for its OpenSSL because it may link it statically.
OPENSSL_VERSION="$(elixir -e '[{_, _, v}] = :crypto.info_lib(); IO.write(v)' | awk '{print $2}')"
MIX_ENV=dev mix licenses.third_party "$RELEASE/lib" \
  "$APP/Contents/Resources/THIRD-PARTY-LICENSES.txt" $OPENSSL_VERSION

REQUIRED_MACOS="$(required_macos "$APP")"
if [[ "$(printf '%s\n%s\n' "$MIN_MACOS" "$REQUIRED_MACOS" | sort -t. -k1,1n -k2,2n | tail -1)" != "$MIN_MACOS" ]]; then
  if [[ -n "${MAS_INSTALLER_IDENTITY:-}" ]]; then
    echo "error: a bundled binary needs macOS ${REQUIRED_MACOS}, Info.plist promises ${MIN_MACOS}" >&2
    exit 1
  fi
  # An Erlang compiled on this Mac runs only on this macOS or newer. Fine for
  # trying the app here; CI packages an Erlang built for older versions.
  /usr/libexec/PlistBuddy -c "Set :LSMinimumSystemVersion ${REQUIRED_MACOS}" "$PLIST"
  echo "==> Minimum macOS of this build: ${REQUIRED_MACOS}"
fi

APP_ENTITLEMENTS="$STORE/app.entitlements"
if [[ -n "${MAS_PROVISIONING_PROFILE:-}" ]]; then
  echo "==> Embedding the provisioning profile…"
  cp "$MAS_PROVISIONING_PROFILE" "$APP/Contents/embedded.provisionprofile"
  # A downloaded file's quarantine flag gets the upload refused.
  xattr -cr "$APP"

  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  security cms -D -i "$MAS_PROVISIONING_PROFILE" -o "$WORK/profile.plist"
  profile_value() {
    /usr/libexec/PlistBuddy -c "Print :Entitlements:$1" "$WORK/profile.plist"
  }
  APP_ID="$(profile_value com.apple.application-identifier)"
  TEAM_ID="$(profile_value com.apple.developer.team-identifier)"
  BUNDLE_ID="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$PLIST")"
  if [[ "$APP_ID" != "${TEAM_ID}.${BUNDLE_ID}" ]]; then
    echo "error: the profile is for ${APP_ID}, not ${BUNDLE_ID}" >&2
    exit 1
  fi

  # TestFlight needs the app to say which profile entry it is.
  APP_ENTITLEMENTS="$WORK/app.entitlements"
  cp "$STORE/app.entitlements" "$APP_ENTITLEMENTS"
  /usr/libexec/PlistBuddy \
    -c "Add :com.apple.application-identifier string ${APP_ID}" \
    -c "Add :com.apple.developer.team-identifier string ${TEAM_ID}" \
    "$APP_ENTITLEMENTS"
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
sign --entitlements "$APP_ENTITLEMENTS" "$APP"
codesign --verify --deep --strict "$APP"

if [[ -n "${MAS_INSTALLER_IDENTITY:-}" ]]; then
  echo "==> Packaging for App Store Connect…"
  productbuild --component "$APP" /Applications --sign "$MAS_INSTALLER_IDENTITY" \
    "$DIST/ElixirTorrent.pkg"
fi

echo "==> Done"
echo "    App: $APP"
