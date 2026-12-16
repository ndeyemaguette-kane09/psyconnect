#!/bin/bash
# arrête la réinstallation automatique

DEST="$HOME/Library/LaunchAgents/com.magui.psyconnect.install-iphone.plist"
launchctl unload "$DEST" 2>/dev/null && echo "Tâche arrêtée."
