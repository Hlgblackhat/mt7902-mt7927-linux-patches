#!/usr/bin/env bash
#
# verify.sh - Post-installation verification for MediaTek MT7902/MT7927
#
# Usage:
#   ./verify.sh
#
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

PASS=0
FAIL=0
WARN=0

pass() { echo -e "  ${GREEN}[PASS]${NC} $*"; PASS=$((PASS + 1)); }
fail() { echo -e "  ${RED}[FAIL]${NC} $*"; FAIL=$((FAIL + 1)); }
warn() { echo -e "  ${YELLOW}[WARN]${NC} $*"; WARN=$((WARN + 1)); }
info() { echo -e "  ${BLUE}[INFO]${NC} $*"; }

echo -e "\n${BLUE}━━━ MediaTek MT7902/MT7927 Verification ━━━${NC}\n"

# ── 1. DKMS Status ──────────────────────────────────────────────────
echo -e "${BLUE}[1/7] DKMS Status${NC}"

DKMS_OUTPUT=$(dkms status 2>/dev/null | grep mediatek-mt7927 || true)
if [ -n "$DKMS_OUTPUT" ]; then
    if echo "$DKMS_OUTPUT" | grep -q "installed"; then
        pass "DKMS module installed: $DKMS_OUTPUT"
    else
        fail "DKMS module not installed: $DKMS_OUTPUT"
    fi
else
    fail "DKMS module not found"
fi

# ── 2. Loaded Modules ───────────────────────────────────────────────
echo -e "\n${BLUE}[2/7] Loaded Kernel Modules${NC}"

REQUIRED_MODULES="mt76 mt76_connac_lib mt792x_lib mac80211 cfg80211 btusb btmtk"
for mod in $REQUIRED_MODULES; do
    if grep -qw "$mod" /proc/modules 2>/dev/null; then
        pass "Module loaded: $mod"
    else
        warn "Module not loaded: $mod"
    fi
done

# Check for either mt7921e or mt7925e
if grep -qwE 'mt7921e|mt7925e' /proc/modules 2>/dev/null; then
    WIFI_MOD=$(grep -oE '^(mt7921e|mt7925e)' /proc/modules | head -1)
    pass "WiFi driver loaded: $WIFI_MOD"
else
    fail "No WiFi driver module loaded (mt7921e/mt7925e)"
fi

# ── 3. WiFi Interface ───────────────────────────────────────────────
echo -e "\n${BLUE}[3/7] WiFi Interface${NC}"

WIFI_IFACE=$(ip link show 2>/dev/null | grep -oE 'wl[a-z0-9]+' | head -1 || true)
if [ -n "$WIFI_IFACE" ]; then
    pass "WiFi interface found: $WIFI_IFACE"

    IFACE_STATE=$(ip link show "$WIFI_IFACE" 2>/dev/null | grep -oE 'state [A-Z]+' || true)
    if echo "$IFACE_STATE" | grep -q "UP"; then
        pass "Interface state: UP"
    else
        warn "Interface state: $IFACE_STATE (may need connection)"
    fi
else
    fail "No WiFi interface detected"
fi

# ── 4. WiFi Networks ────────────────────────────────────────────────
echo -e "\n${BLUE}[4/7] Available WiFi Networks${NC}"

if command -v nmcli &>/dev/null; then
    NETWORK_COUNT=$(nmcli device wifi list 2>/dev/null | tail -n +2 | wc -l || echo "0")
    if [ "$NETWORK_COUNT" -gt 0 ]; then
        pass "Found $NETWORK_COUNT WiFi networks"
        info "Top networks:"
        nmcli device wifi list 2>/dev/null | head -6 | tail -5 | while read -r line; do
            info "  $line"
        done
    else
        warn "No WiFi networks found (may be out of range or interface down)"
    fi
else
    warn "nmcli not available, skipping network scan"
fi

# ── 5. Bluetooth ────────────────────────────────────────────────────
echo -e "\n${BLUE}[5/7] Bluetooth${NC}"

# Check USB device
BT_USB=$(lsusb 2>/dev/null | grep -iE '13d3:3579|0489:e13a|0489:e10f|0489:e110|0489:e0fa|0489:e116|13d3:3588' | head -1 || true)
if [ -n "$BT_USB" ]; then
    pass "Bluetooth USB device: $BT_USB"
else
    warn "No known Bluetooth USB device found"
fi

# Check rfkill
BT_BLOCKED=$(rfkill list 2>/dev/null | grep -A 2 -i bluetooth | grep "Soft blocked: yes" || true)
if [ -z "$BT_BLOCKED" ]; then
    pass "Bluetooth not blocked"
else
    warn "Bluetooth is soft-blocked. Run: rfkill unblock bluetooth"
fi

# Check hci
HCI_DEV=$(bluetoothctl list 2>/dev/null | head -1 || true)
if [ -n "$HCI_DEV" ]; then
    pass "Bluetooth controller: $HCI_DEV"
else
    # Fallback: check via hciconfig or /sys
    if [ -d /sys/class/bluetooth/hci0 ]; then
        pass "Bluetooth controller: hci0 (via sysfs)"
    else
        warn "No Bluetooth controller detected"
    fi
fi

# ── 6. Firmware Files ───────────────────────────────────────────────
echo -e "\n${BLUE}[6/7] Firmware Files${NC}"

FW_DIR="/usr/lib/firmware/mediatek/mt7927"
FW_FILES="BT_RAM_CODE_MT6639_2_1_hdr.bin WIFI_MT6639_PATCH_MCU_2_1_hdr.bin WIFI_RAM_CODE_MT6639_2_1.bin"

if [ -d "$FW_DIR" ]; then
    pass "Firmware directory exists: $FW_DIR"
    for fw in $FW_FILES; do
        if [ -f "$FW_DIR/$fw" ]; then
            pass "Firmware present: $fw"
        else
            fail "Firmware missing: $fw"
        fi
    done
else
    fail "Firmware directory not found: $FW_DIR"
fi

# ── 7. Kernel Messages ──────────────────────────────────────────────
echo -e "\n${BLUE}[7/7] Kernel Messages (recent)${NC}"

ERRORS=$(dmesg 2>/dev/null | grep -iE 'mt7921|mt7925|mt76' | grep -iE 'error|fail|oops|panic|NULL' | tail -5 || true)
if [ -z "$ERRORS" ]; then
    pass "No errors in kernel messages"
else
    fail "Errors found in kernel messages:"
    echo "$ERRORS" | while read -r line; do
        echo -e "    ${RED}$line${NC}"
    done
fi

# Show last few driver messages
LAST_MSG=$(dmesg 2>/dev/null | grep -iE 'mt7921|mt7925|btusb' | tail -3 || true)
if [ -n "$LAST_MSG" ]; then
    info "Last driver messages:"
    echo "$LAST_MSG" | while read -r line; do
        info "  $line"
    done
fi

# ── Summary ─────────────────────────────────────────────────────────
echo -e "\n${BLUE}━━━ Summary ━━━${NC}"
echo ""
echo -e "  ${GREEN}Passed: $PASS${NC}"
echo -e "  ${RED}Failed: $FAIL${NC}"
echo -e "  ${YELLOW}Warnings: $WARN${NC}"
echo ""

if [ "$FAIL" -eq 0 ]; then
    echo -e "${GREEN}All checks passed! WiFi and Bluetooth should be working.${NC}"
else
    echo -e "${RED}Some checks failed. Review the output above for details.${NC}"
    echo ""
    echo "Common fixes:"
    echo "  - Reboot the system"
    echo "  - Run: sudo dkms install mediatek-mt7927/2.11"
    echo "  - Check dmesg for detailed errors"
fi

echo ""
