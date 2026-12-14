# shellcheck shell=bash
# Shared by the DMG and the Mac App Store builds. Expects ROOT and LOCKFILE.

build_release() {
  echo "==> Building release (prod, desktop)…"
  export ELIXIR_TORRENT_DESKTOP_BUILD=1
  export MIX_ENV=prod

  if [[ "$LOCKFILE" == "mix.lock" ]]; then
    echo "==> Engine: elixir_torrent from Hex (mix.lock)"
    mix deps.get --only prod --check-locked
  else
    echo "==> Engine: local checkout (${LOCKFILE})"
    mix deps.get --only prod
  fi
  MIX_ENV=prod mix compile
  mix phx.digest.clean --all
  mix assets.deploy

  RELEASE="$ROOT/_build/prod/rel/elixir_torrent_web_ui"

  rm -rf "$RELEASE"
  mix release --overwrite
}

# compile_launcher OUTPUT MIN_MACOS [swiftc arguments and sources…]
compile_launcher() {
  local output="$1" min_macos="$2"
  shift 2
  swiftc "$@" \
    -o "$output" \
    -target "$(uname -m)-apple-macos${min_macos}" \
    -framework AppKit \
    -framework IOKit \
    -swift-version 6 \
    -strict-memory-safety \
    -O
  chmod +x "$output"
}

mach_o_files() {
  find "$1" -type f -print0 | while IFS= read -r -d '' file; do
    case "$(file -b "$file")" in
      *Mach-O*) printf '%s\n' "$file" ;;
    esac
  done
}

# Libraries a binary loads from a package manager, which other Macs do not have.
foreign_dependencies() {
  otool -L "$1" | awk 'NR > 1 && $1 ~ /^\/(opt\/homebrew|usr\/local|opt\/local)\// {print $1}'
}

# vendor_dylibs DIRECTORY IDENTITY
# Copies every such library next to the binary that needs it and points the
# binary there. Editing a binary voids its signature, so each one is re-signed.
vendor_dylibs() {
  local tree="$1" identity="$2" file dep target changed=1

  while [[ "$changed" == 1 ]]; do
    changed=0
    while IFS= read -r file; do
      for dep in $(foreign_dependencies "$file"); do
        target="$(dirname "$file")/$(basename "$dep")"
        if [[ ! -f "$target" ]]; then
          echo "==> Bundling $(basename "$dep")"
          cp "$dep" "$target"
          chmod u+w "$target"
        fi
        chmod u+w "$file"
        # A library's own id is listed among its dependencies.
        if [[ "$file" == "$target" ]]; then
          install_name_tool -id "@loader_path/$(basename "$dep")" "$file" 2>/dev/null
        else
          install_name_tool -change "$dep" "@loader_path/$(basename "$dep")" "$file" 2>/dev/null
        fi
        codesign --force --sign "$identity" "$file" 2>/dev/null
        changed=1
      done
    done < <(mach_o_files "$tree")
  done
}

# The newest macOS any binary in the bundle was built for.
required_macos() {
  local file
  while IFS= read -r file; do
    otool -l "$file" | awk '/minos/ {print $2}'
  done < <(mach_o_files "$1") | sort -t. -k1,1n -k2,2n | tail -1
}
