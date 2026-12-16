#!/bin/bash
# active la réinstallation automatique de l'app sur l'iPhone tous les 5 jours

PLIST="com.magui.psyconnect.install-iphone.plist"
SRC="$(cd "$(dirname "$0")" && pwd)/$PLIST"
DEST="$HOME/Library/LaunchAgents/$PLIST"

mkdir -p "$HOME/Library/LaunchAgents" "$(cd "$(dirname "$0")/../.." && pwd)/logs"
launchctl unload "$DEST" 2>/dev/null
cp "$SRC" "$DEST"
launchctl load "$DEST" && echo "Tâche activée : réinstallation tous les 5 jours."
