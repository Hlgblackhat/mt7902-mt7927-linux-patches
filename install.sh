#!/usr/bin/env bash
#
# install.sh - Automatic installer for MediaTek MT7902/MT7927 WiFi + Bluetooth
#
# Supports: Fedora, Arch/EndeavourOS, Ubuntu/Debian
#
# Usage:
#   sudo ./install.sh              # Full installation
#   sudo ./install.sh --dry-run    # Check hardware and dependencies only
#   sudo ./install.sh --no-reload  # Install but don't reload modules
#   ./install.sh --help            # Show help
#
set -euo pipefail

# ── Colors ──────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info()    { echo -e "${BLUE}[INFO]${NC} $*"; }
ok()      { echo -e "${GREEN}[OK]${NC} $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC} $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*"; }
step()    { echo -e "\n${BLUE}━━━ $* ━━━${NC}"; }

# ── Flags ───────────────────────────────────────────────────────────
DRY_RUN=false
NO_RELOAD=false
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

for arg in "$@"; do
    case "$arg" in
        --dry-run)   DRY_RUN=true ;;
        --no-reload) NO_RELOAD=true ;;
        --help|-h)
            echo "Usage: sudo $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --dry-run    Check hardware and dependencies without installing"
            echo "  --no-reload  Install DKMS but don't reload kernel modules"
            echo "  --help       Show this help message"
            exit 0
            ;;
        *)
            error "Unknown option: $arg"
            echo "Run '$0 --help' for usage."
            exit 1
            ;;
    esac
done

# ── Root check ──────────────────────────────────────────────────────
if [ "$DRY_RUN" = false ] && [ "$(id -u)" -ne 0 ]; then
    error "This script must be run as root (use sudo)."
    exit 1
fi

# ── Step 1: Detect distribution ─────────────────────────────────────
step "Step 1: Detecting distribution"

PKG_MGR=""
KERNEL_PKG=""
DKMS_PKG=""
EXTRA_DEPS=""

if [ -f /etc/fedora-release ] || [ -f /etc/redhat-release ]; then
    PKG_MGR="dnf"
    KERNEL_PKG="kernel-devel kernel-headers"
    DKMS_PKG="dkms"
    EXTRA_DEPS="gcc make python3 curl patch git"
    ok "Detected: Fedora/RHEL"
elif [ -f /etc/arch-release ] || [ -f /etc/manjaro-release ]; then
    PKG_MGR="pacman"
    KERNEL_PKG="linux-headers"
    DKMS_PKG="dkms"
    EXTRA_DEPS="base-devel python3 curl patch git"
    ok "Detected: Arch/Manjaro/EndeavourOS"
elif [ -f /etc/debian_version ] || [ -f /etc/os-release ]; then
    if grep -qiE 'ubuntu|debian|mint|pop' /etc/os-release 2>/dev/null; then
        PKG_MGR="apt"
        KERNEL_PKG="linux-headers-$(uname -r)"
        DKMS_PKG="dkms"
        EXTRA_DEPS="build-essential python3 curl patch git"
        ok "Detected: Ubuntu/Debian/Mint"
    else
        error "Unsupported distribution. Only Fedora, Arch, and Ubuntu/Debian are supported."
        exit 1
    fi
else
    error "Unsupported distribution. Only Fedora, Arch, and Ubuntu/Debian are supported."
    exit 1
fi

if [ "$DRY_RUN" = true ]; then
    info "Dry-run mode: would install: $PKG_MGR install $DKMS_PKG $KERNEL_PKG $EXTRA_DEPS"
fi

# ── Step 2: Verify hardware ─────────────────────────────────────────
step "Step 2: Verifying hardware"

WIFI_DETECTED=false
BT_DETECTED=false

# Check for MT7902/MT7927 WiFi
if lspci -nn 2>/dev/null | grep -qE '14c3:(7902|7927|6639|0738)'; then
    WIFI_DEVICE=$(lspci -nn 2>/dev/null | grep -E '14c3:(7902|7927|6639|0738)' | head -1)
    ok "WiFi device detected: $WIFI_DEVICE"
    WIFI_DETECTED=true
else
    warn "No MediaTek MT7902/MT7927 WiFi device found in lspci."
    warn "The script will continue but WiFi may not work."
fi

# Check for Bluetooth
if lsusb 2>/dev/null | grep -qiE '13d3:3579|0489:e13a|0489:e10f|0489:e110|0489:e0fa|0489:e116|13d3:3588'; then
    BT_DEVICE=$(lsusb 2>/dev/null | grep -iE '13d3:3579|0489:e13a|0489:e10f|0489:e110|0489:e0fa|0489:e116|13d3:3588' | head -1)
    ok "Bluetooth device detected: $BT_DEVICE"
    BT_DETECTED=true
else
    warn "No known MediaTek Bluetooth device found in lsusb."
    warn "The script will continue but Bluetooth may not work."
fi

if [ "$DRY_RUN" = true ]; then
    info "Hardware check complete. Exiting (dry-run)."
    exit 0
fi

# ── Step 3: Install dependencies ────────────────────────────────────
step "Step 3: Installing dependencies"

install_deps() {
    case "$PKG_MGR" in
        dnf)
            dnf install -y "$DKMS_PKG" $KERNEL_PKG $EXTRA_DEPS
            ;;
        pacman)
            pacman -Syu --noconfirm --needed "$DKMS_PKG" $KERNEL_PKG $EXTRA_DEPS
            ;;
        apt)
            apt-get update
            apt-get install -y "$DKMS_PKG" $KERNEL_PKG $EXTRA_DEPS
            ;;
    esac
}

if install_deps; then
    ok "Dependencies installed successfully."
else
    error "Failed to install dependencies."
    exit 1
fi

# ── Step 4: Obtain DKMS source ──────────────────────────────────────
step "Step 4: Obtaining DKMS source"

DKMS_DIR=""
DKMS_VERSION="2.11"

# Check common local locations first
if [ -d "/home/haider/mt7902_work/mediatek-mt7927-dkms" ]; then
    DKMS_DIR="/home/haider/mt7902_work/mediatek-mt7927-dkms"
    ok "Using existing local DKMS source: $DKMS_DIR"
elif [ -d "$SCRIPT_DIR/mediatek-mt7927-dkms" ]; then
    DKMS_DIR="$SCRIPT_DIR/mediatek-mt7927-dkms"
    ok "Using existing DKMS source: $DKMS_DIR"
else
    info "Cloning mediatek-mt7927-dkms from GitHub..."
    DKMS_DIR="$SCRIPT_DIR/mediatek-mt7927-dkms"
    if [ -d "$DKMS_DIR" ]; then
        cd "$DKMS_DIR" && git pull origin main
    else
        git clone https://github.com/jetm/mediatek-mt7927-dkms.git "$DKMS_DIR"
    fi
    ok "DKMS source ready at: $DKMS_DIR"
fi

# ── Step 5: Download and extract sources ────────────────────────────
step "Step 5: Downloading kernel source and firmware"

cd "$DKMS_DIR"

if [ ! -f "linux-7.0.tar.xz" ] && [ ! -f "linux-6.19.tar.xz" ]; then
    info "Downloading kernel source and driver firmware..."
    make download
    ok "Download complete."
else
    ok "Kernel source tarball already exists."
fi

info "Extracting and patching sources..."
make sources
ok "Sources extracted and patched."

# ── Step 6: Apply custom patches ────────────────────────────────────
step "Step 6: Applying custom patches"

CUSTOM_PATCH="$SCRIPT_DIR/patches/mt7921-fix-null-pointer-chanswitch.patch"

if [ -f "$CUSTOM_PATCH" ]; then
    info "Applying NULL pointer fix for channel switch..."
    if patch -d "$DKMS_DIR/_build/mt76" -p1 < "$CUSTOM_PATCH" 2>/dev/null; then
        ok "Custom patch applied successfully."
    else
        warn "Patch may already be applied or failed. Continuing..."
    fi
else
    warn "Custom patch not found at: $CUSTOM_PATCH"
    warn "The NULL pointer fix will not be applied."
fi

# ── Step 7: Install DKMS ────────────────────────────────────────────
step "Step 7: Installing DKMS module"

info "Running make install..."
make install

# Check if DKMS module is already registered
if dkms status 2>/dev/null | grep -q "mediatek-mt7927"; then
    info "Removing existing DKMS module..."
    dkms remove mediatek-mt7927/$DKMS_VERSION -k "$(uname -r)" 2>/dev/null || true
fi

info "Adding DKMS module..."
dkms add mediatek-mt7927/$DKMS_VERSION

info "Building DKMS module (this may take a few minutes)..."
dkms build mediatek-mt7927/$DKMS_VERSION -k "$(uname -r)"

info "Installing DKMS module..."
dkms install mediatek-mt7927/$DKMS_VERSION -k "$(uname -r)"

ok "DKMS module installed successfully."

# ── Step 8: Reload modules ──────────────────────────────────────────
if [ "$NO_RELOAD" = false ]; then
    step "Step 8: Reloading kernel modules"

    info "Unloading old modules..."
    modprobe -r mt7925e mt7921e btusb 2>/dev/null || true
    sleep 2

    info "Loading new modules..."
    modprobe mt7925e
    modprobe btusb

    ok "Modules reloaded."
else
    step "Step 8: Skipped (--no-reload)"
    info "Modules not reloaded. Reboot to apply changes."
fi

# ── Step 9: Verification ────────────────────────────────────────────
step "Step 9: Verification"

echo ""
info "DKMS Status:"
dkms status 2>/dev/null || true

echo ""
info "Loaded modules:"
lsmod 2>/dev/null | grep -E 'mt76|btusb|btmtk' || true

echo ""
info "Network interfaces:"
ip link show 2>/dev/null | grep -E 'wl|wlo|wlan' || true

echo ""
info "Bluetooth status:"
rfkill list 2>/dev/null | grep -A 2 -i bluetooth || true

echo ""
info "Recent kernel messages:"
dmesg 2>/dev/null | grep -iE 'mt7921|mt7925|btusb' | tail -5 || true

echo ""

# ── Step 10: Summary ────────────────────────────────────────────────
step "Installation complete"

WIFI_IFACE=$(ip link show 2>/dev/null | grep -oE 'wl[a-z0-9]+' | head -1 || true)
BT_ACTIVE=$(rfkill list 2>/dev/null | grep -c "Soft blocked: no" | head -1 || true)

if [ -n "$WIFI_IFACE" ]; then
    ok "WiFi interface detected: $WIFI_IFACE"
else
    warn "WiFi interface not detected. You may need to reboot."
fi

if [ "$BT_ACTIVE" -gt 0 ] 2>/dev/null; then
    ok "Bluetooth is not blocked."
else
    warn "Bluetooth may be blocked. Run: rfkill unblock bluetooth"
fi

echo ""
ok "If WiFi is working, you should see networks with:"
echo "   nmcli device wifi list"
echo ""
ok "To verify Bluetooth:"
echo "   bluetoothctl"
echo "   [bluetooth]# scan on"
echo ""

if [ "$NO_RELOAD" = true ]; then
    warn "Remember to reboot for changes to take effect."
fi

ok "Done!"
