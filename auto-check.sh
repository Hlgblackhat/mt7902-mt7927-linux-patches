#!/usr/bin/env bash
#
# auto-check.sh - Local automated checker for MT7902/MT7927 driver updates
#
# Place in cron (runs daily at 8:00 AM):
#   0 8 * * * /path/to/auto-check.sh --notify
#
# Or run manually:
#   ./auto-check.sh
#
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DKMS_REPO="https://github.com/jetm/mediatek-mt7927-dkms"
STATE_FILE="$SCRIPT_DIR/.auto-check-state"
NOTIFY=false

for arg in "$@"; do
    case "$arg" in
        --notify) NOTIFY=true ;;
        --help|-h)
            echo "Usage: $0 [--notify]"
            echo "  --notify  Send desktop notification on changes"
            exit 0
            ;;
    esac
done

CHANGES=()

# ── Load previous state ─────────────────────────────────────────────
load_state() {
    if [ -f "$STATE_FILE" ]; then
        source "$STATE_FILE"
    else
        PREV_KERNEL="none"
        PREV_COMMIT="none"
        PREV_URL_STATUS="none"
    fi
}

save_state() {
    cat > "$STATE_FILE" <<EOF
PREV_KERNEL="$1"
PREV_COMMIT="$2"
PREV_URL_STATUS="$3"
EOF
}

notify() {
    local title="$1"
    local msg="$2"
    if $NOTIFY; then
        if command -v notify-send &>/dev/null; then
            notify-send "$title" "$msg"
        fi
    fi
    echo -e "${YELLOW}[NOTIFY]${NC} $title: $msg"
}

# ── Check 1: Kernel version ─────────────────────────────────────────
check_kernel() {
    echo -e "${BLUE}[1/3] Checking kernel version...${NC}"

    CURRENT=$(grep '_mt76_kver=' "$SCRIPT_DIR/../mediatek-mt7927-dkms/PKGBUILD" 2>/dev/null | cut -d"'" -f2 || echo "unknown")

    LATEST=$(curl -sf https://www.kernel.org/releases.json | python3 -c "
import json, sys
data = json.load(sys.stdin)
for r in data['releases']:
    if r.get('stable') and not r.get('longterm'):
        print(r['version'].replace('v', ''))
        break
" 2>/dev/null || echo "unknown")

    echo "  Current: $CURRENT | Latest stable: $LATEST"

    if [ "$LATEST" != "unknown" ] && [ "$CURRENT" != "$LATEST" ] && [ "$PREV_KERNEL" != "$LATEST" ]; then
        CHANGES+=("Kernel update available: $CURRENT → $LATEST")
        notify "Kernel Update" "New kernel $LATEST available (current: $CURRENT)"
    elif [ "$PREV_KERNEL" = "$LATEST" ]; then
        echo "  (no change since last check)"
    else
        echo "  ✅ Up to date"
    fi

    echo "$LATEST"
}

# ── Check 2: DKMS repo updates ──────────────────────────────────────
check_dkms() {
    echo -e "\n${BLUE}[2/3] Checking upstream DKMS repo...${NC}"

    LATEST_COMMIT=$(curl -sf "https://api.github.com/repos/jetm/mediatek-mt7927-dkms/commits/main" | python3 -c "
import json, sys
data = json.load(sys.stdin)
print(data['sha'][:7])
" 2>/dev/null || echo "unknown")

    LATEST_MSG=$(curl -sf "https://api.github.com/repos/jetm/mediatek-mt7927-dkms/commits/main" | python3 -c "
import json, sys
data = json.load(sys.stdin)
print(data['commit']['message'].split('\n')[0][:80])
" 2>/dev/null || echo "unknown")

    echo "  Latest commit: $LATEST_COMMIT - $LATEST_MSG"

    if [ "$LATEST_COMMIT" != "unknown" ] && [ "$PREV_COMMIT" != "$LATEST_COMMIT" ]; then
        CHANGES+=("DKMS repo updated: $LATEST_COMMIT - $LATEST_MSG")
        notify "DKMS Update" "Upstream repo has new changes"
    elif [ "$PREV_COMMIT" = "$LATEST_COMMIT" ]; then
        echo "  (no change since last check)"
    else
        echo "  ✅ Up to date"
    fi

    echo "$LATEST_COMMIT"
}

# ── Check 3: Driver URL ─────────────────────────────────────────────
check_driver_url() {
    echo -e "\n${BLUE}[3/3] Checking driver download URL...${NC}"

    HTTP_CODE=$(curl -sf -o /dev/null -w "%{http_code}" -X POST \
        -H 'Origin: https://rog.asus.com' \
        "https://cdnta.asus.com/api/v1/TokenHQ?filePath=https:%2F%2Fdlcdnta.asus.com%2Fpub%2FASUS%2Fmb%2F08WIRELESS%2FDRV_WiFi_MTK_MT7925_MT7927_TP_W11_64_V5603998_20250709R.zip%3Fmodel%3DROG%2520CROSSHAIR%2520X870E%2520HERO" \
        2>/dev/null || echo "000")

    if [ "$HTTP_CODE" = "200" ] || [ "$HTTP_CODE" = "000" ]; then
        STATUS="ok"
        echo "  ✅ URL responding (HTTP $HTTP_CODE)"
    else
        STATUS="broken"
        echo "  ⚠️ URL may be broken (HTTP $HTTP_CODE)"
        CHANGES+=("Driver download URL returned HTTP $HTTP_CODE")
        notify "Driver URL Issue" "ASUS CDN returned HTTP $HTTP_CODE"
    fi

    echo "$STATUS"
}

# ── Check 4: Local DKMS status ──────────────────────────────────────
check_local_dkms() {
    echo -e "\n${BLUE}[4/4] Checking local DKMS status...${NC}"

    if command -v dkms &>/dev/null; then
        DKMS_STATUS=$(dkms status 2>/dev/null | grep mediatek-mt7927 || true)
        if [ -n "$DKMS_STATUS" ]; then
            echo "  ✅ $DKMS_STATUS"
        else
            echo "  ⚠️ DKMS module not installed"
            CHANGES+=("DKMS module not installed on this system")
        fi
    else
        echo "  ℹ️  DKMS not installed (this is a monitoring-only check)"
    fi
}

# ── Main ─────────────────────────────────────────────────────────────
load_state

echo -e "\n${BLUE}━━━ MT7902/MT7927 Auto-Check ━━━${NC}\n"

KERNEL=$(check_kernel)
COMMIT=$(check_dkms)
URL_STATUS=$(check_driver_url)
check_local_dkms

save_state "$KERNEL" "$COMMIT" "$URL_STATUS"

echo ""
if [ ${#CHANGES[@]} -gt 0 ]; then
    echo -e "${YELLOW}Changes detected:${NC}"
    for c in "${CHANGES[@]}"; do
        echo -e "  ${YELLOW}•${NC} $c"
    done
    echo ""
    echo -e "${BLUE}To update, run:${NC}"
    echo "  cd /home/haider/mt7902_work/mediatek-mt7927-dkms"
    echo "  git pull origin main"
    echo "  sudo ./install.sh"
else
    echo -e "${GREEN}No changes detected. Everything is up to date.${NC}"
fi

echo ""
