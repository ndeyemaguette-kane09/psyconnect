#!/bin/bash
# installe l'app en mode release sur l'iPhone branché : ./install-iphone.sh [adresse-du-backend]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$SCRIPT_DIR/frontend/psyconnect"
API_URL="${1:-http://MacBook-Pro-de-ndeye.local:8080}"

notify() {
  osascript -e "display notification \"$1\" with title \"PsyConnect\"" >/dev/null 2>&1
}

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

cd "$APP" || exit 1

echo -e "${YELLOW}Recherche de l'iPhone${NC}"
DEVICE_ID=$(flutter devices --machine 2>/dev/null | python3 -c '
import json, sys
try:
    devices = json.load(sys.stdin)
except ValueError:
    devices = []
for d in devices:
    if d.get("targetPlatform") == "ios" and not d.get("emulator"):
        print(d["id"])
        break
')

if [ -z "$DEVICE_ID" ]; then
  echo -e "${RED}Aucun iPhone trouvé.${NC}"
  echo "Branche le téléphone en USB (ou même Wi-Fi que le Mac), déverrouille-le,"
  echo "accepte « Faire confiance à cet ordinateur », puis relance le script."
  notify "iPhone introuvable : réinstallation de l'app à faire à la main"
  exit 1
fi

echo -e "${GREEN}iPhone trouvé : $DEVICE_ID${NC}"
echo -e "${YELLOW}Compilation en mode release (backend : $API_URL)${NC}"

flutter build ios --release --dart-define=API_BASE_URL="$API_URL" || {
  echo -e "${RED}La compilation a échoué.${NC}"
  notify "La compilation de l'app a échoué"
  exit 1
}

echo -e "${YELLOW}Mise à jour sur l'iPhone (tes données et ta connexion sont gardées)${NC}"
xcrun devicectl device install app --device "$DEVICE_ID" build/ios/iphoneos/Runner.app || {
  echo -e "${RED}La mise à jour a échoué. L'app déjà installée n'a pas été touchée.${NC}"
  notify "La mise à jour de l'app a échoué"
  exit 1
}

echo ""
echo -e "${GREEN}PsyConnect est installée.${NC}"
echo "Tu peux débrancher le téléphone : l'app s'ouvre seule pendant 7 jours."
if launchctl list 2>/dev/null | grep -q com.magui.psyconnect.install-iphone; then
  echo "La mise à jour automatique est active : le Mac la refera tout seul dans 5 jours."
else
  echo "La mise à jour automatique n'est pas active."
  echo "Lance une seule fois : ./deploy/iphone/activer.sh"
fi
notify "App mise à jour sur l'iPhone pour 7 jours"
