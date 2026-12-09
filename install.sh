#!/bin/sh
# Dotless installer: curl -fsSL https://raw.githubusercontent.com/mes28io/dotless/main/install.sh | sh
set -e
URL="${DOTLESS_URL:-https://github.com/mes28io/dotless/releases/latest/download/Dotless.zip}"
DEST="$HOME/Applications"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "→ Downloading Dotless"
curl -fsSL "$URL" -o "$TMP/Dotless.zip"
ditto -x -k "$TMP/Dotless.zip" "$TMP"

pkill -x Dotless 2>/dev/null && sleep 1 || true
mkdir -p "$DEST"
rm -rf "$DEST/Dotless.app"
mv "$TMP/Dotless.app" "$DEST/Dotless.app"
xattr -dr com.apple.quarantine "$DEST/Dotless.app" 2>/dev/null || true

echo "→ Installed to $DEST/Dotless.app"
open "$DEST/Dotless.app" 2>/dev/null || { sleep 1; open "$DEST/Dotless.app"; }
echo "✓ Dotless is in your menu bar. Turning a switch off puts that setting back."
