#!/bin/sh
# Restores your Dock/Finder settings, then removes Dotless.
APP="$HOME/Applications/Dotless.app"
[ -x "$APP/Contents/MacOS/Dotless" ] && "$APP/Contents/MacOS/Dotless" restore >/dev/null 2>&1 && "$APP/Contents/MacOS/Dotless" unregister >/dev/null 2>&1
pkill -x Dotless 2>/dev/null || true
rm -rf "$APP"
defaults delete io.mes28.dotless >/dev/null 2>&1 || true
echo "✓ Dotless removed and your settings are restored."
