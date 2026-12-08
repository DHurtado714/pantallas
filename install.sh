#!/bin/sh
# Installs (or updates) Pantallas from the latest GitHub release.
#   curl -fsSL https://raw.githubusercontent.com/DHurtado714/pantallas/main/install.sh | sh
# PANTALLAS_DIR changes the destination folder (default: /Applications, or ~/Applications if not writable).
set -eu

main() {
  base="https://github.com/DHurtado714/pantallas/releases/latest/download"
  bundle_id="com.naranjo.pantallas"

  [ "$(uname -s)" = "Darwin" ] || fail "Pantallas solo funciona en macOS."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || fail "Pantallas necesita macOS 26 o posterior."

  dest="${PANTALLAS_DIR:-/Applications}"
  if [ -z "${PANTALLAS_DIR:-}" ] && [ ! -w "$dest" ]; then dest="$HOME/Applications"; fi
  mkdir -p "$dest"
  app="$dest/Pantallas.app"

  if pgrep -x Pantallas >/dev/null 2>&1; then fail "Cierra Pantallas y vuelve a ejecutar el instalador."; fi
  if [ -e "$app" ]; then
    found=$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
    [ "$found" = "$bundle_id" ] || fail "$app ya existe y no es esta app. No se tocó."
  fi

  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT

  echo "Descargando Pantallas..."
  curl -fsSL "$base/Pantallas.zip" -o "$tmp/Pantallas.zip"
  curl -fsSL "$base/Pantallas.zip.sha256" -o "$tmp/Pantallas.zip.sha256"
  (cd "$tmp" && shasum -a 256 -c Pantallas.zip.sha256 >/dev/null) || fail "La descarga no coincide con su suma de verificación."

  ditto -x -k "$tmp/Pantallas.zip" "$tmp/unzipped"
  [ -d "$tmp/unzipped/Pantallas.app" ] || fail "El archivo descargado no contiene Pantallas.app."
  rm -rf "$app"
  ditto "$tmp/unzipped/Pantallas.app" "$app"
  # The app is not notarized by Apple: without this, Gatekeeper would refuse to open it.
  xattr -dr com.apple.quarantine "$app" 2>/dev/null || true

  echo "Instalada en $app"
}

fail() {
  echo "Error: $1" >&2
  exit 1
}

# Wrapped in main so a truncated download never runs half a script.
main "$@"
