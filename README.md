# MediaTek MT7902/MT7927 Linux Patches

Out-of-tree kernel patches to enable **MediaTek MT7902 (WiFi 6E)** and **MT7927 (WiFi 7)** wireless adapter support on Linux.

These chips are not supported in mainline Linux as of kernel 7.0. This repository provides a fully automated installer that downloads, patches, builds, and installs the required DKMS modules for WiFi and Bluetooth.

## Supported Hardware

| Chip | WiFi | Bluetooth | PCI ID | USB ID |
|------|------|-----------|--------|--------|
| MT7902 | WiFi 6E | BT (variant 0x7902) | `14c3:7902` | `13d3:3579` |
| MT7927 | WiFi 7 | BT (MT6639) | `14c3:7927` | varies by OEM |

## Supported Distributions

| Distribution | Kernel | Package Manager |
|-------------|--------|----------------|
| Fedora 42+ | 6.17+ | dnf |
| Arch Linux / EndeavourOS / Manjaro | 6.17+ | pacman |
| Ubuntu 24.04+ / Debian 13+ | 6.17+ | apt |
| Linux Mint 22+ | 6.17+ | apt |

## Quick Start (Automated)

The easiest way to install is using the included `install.sh` script:

```bash
# Clone this repository
git clone https://github.com/Hlgblackhat/mt7902-mt7927-linux-patches.git
cd mt7902-mt7927-linux-patches

# Run the automated installer
sudo ./install.sh

# Verify everything works
./verify.sh
```

That's it. The script will:

1. Detect your distribution and install dependencies
2. Verify your hardware is compatible
3. Download kernel sources and firmware
4. Apply all patches (including the NULL pointer fix)
5. Build and install the DKMS module
6. Reload kernel modules
7. Verify WiFi and Bluetooth are working

### Script Options

```bash
sudo ./install.sh --dry-run    # Check hardware and dependencies without installing
sudo ./install.sh --no-reload  # Install DKMS but don't reload modules (reboot instead)
./install.sh --help            # Show help
```

### Verification

After installation, run the verification script:

```bash
./verify.sh
```

This checks DKMS status, loaded modules, WiFi interface, Bluetooth, firmware files, and kernel messages.

## Automated Updates

This repository includes automation to keep the driver up to date with kernel changes:

### GitHub Actions (Automatic)

Two workflows run automatically on this repository:

| Workflow | Trigger | What it does |
|----------|---------|-------------|
| **Kernel & Upstream Tracker** | Every Monday 6AM UTC | Checks for new kernel releases, upstream DKMS repo updates, and driver URL validity. Creates a GitHub issue if changes are detected. |
| **Build Test** | On push/PR to main | Validates script syntax, checks file integrity, and verifies patch format. |

No action needed from you — if something changes, an issue will appear in this repo.

### Local Auto-Check (Optional)

For local monitoring, run the daily checker:

```bash
# Run manually
./auto-check.sh

# Set up daily cron job at 8:00 AM
./setup-cron.sh

# Remove cron job
./setup-cron.sh --remove
```

The auto-check verifies:
- Latest stable kernel version vs. what the DKMS targets
- Upstream DKMS repo for new commits
- Driver download URL availability
- Local DKMS module status

Logs are written to `auto-check.log` and desktop notifications are sent if `--notify` is used.

## Manual Installation

If you prefer to install manually or need more control:

### Prerequisites

```bash
# Fedora
sudo dnf install dkms kernel-devel kernel-headers gcc make python3 curl patch git

# Arch/EndeavourOS
sudo pacman -S dkms linux-headers base-devel python3 curl patch git

# Ubuntu/Debian
sudo apt install dkms linux-headers-$(uname -r) build-essential python3 curl patch git
```

### Build and Install

```bash
# 1. Clone the DKMS base repository
git clone https://github.com/jetm/mediatek-mt7927-dkms.git
cd mediatek-mt7927-dkms

# 2. Download kernel source and driver firmware
make download

# 3. Extract and patch sources
make sources

# 4. Apply the NULL pointer fix (critical - prevents kernel panics)
patch -d _build/mt76 -p1 < /path/to/mt7902-mt7927-linux-patches/patches/mt7921-fix-null-pointer-chanswitch.patch

# 5. Install DKMS tree and firmware
sudo make install

# 6. Register, build, and install the DKMS module
sudo dkms add mediatek-mt7927/2.11
sudo dkms build mediatek-mt7927/2.11
sudo dkms install mediatek-mt7927/2.11

# 7. Reload kernel modules
sudo modprobe -r mt7925e mt7921e btusb
sudo modprobe mt7925e
sudo modprobe btusb
```

Or simply reboot after step 6.

## Contents

| File | Description |
|------|-------------|
| `install.sh` | Automated installer (multi-distro support) |
| `verify.sh` | Post-installation verification script |
| `auto-check.sh` | Local automated checker (for cron) |
| `setup-cron.sh` | One-command cron setup |
| `SOLUTION.md` | Full crash analysis, root cause, and detailed guide |
| `patches/` | Custom patches (including NULL pointer fix) |
| `patches/*.md` | Descriptions of each patch applied |
| `.github/workflows/` | GitHub Actions for automated tracking |

## Key Fixes

- **MT7902 PCI device ID** and chip ID support in mt76 driver
- **MT7927 hardware initialization**, DMA config, and interrupt handling
- **320MHz bandwidth** support for WiFi 7
- **NULL pointer dereference fix** in `mt7921_channel_switch_rx_beacon()` (prevents kernel panics when AP sends channel switch announcements)
- **MT6639 Bluetooth support** with device IDs for multiple OEMs
- **Kernel compatibility fixes** for pre-7.0 kernels

## Patch Inventory

### WiFi Patches (mt76 driver)

| # | Patch | Description |
|---|-------|-------------|
| 1 | `mt7902-wifi-6.19.patch` | MT7902 WiFi 6E chip support |
| 2 | `mt7927-wifi-01` | Fix stale pointer comparisons in changev |
| 3 | `mt7927-wifi-02` | Add 320MHz bandwidth to BSS RLM TLV |
| 4 | `mt7927-wifi-03` | Handle 320MHz in RXV and TXS |
| 5 | `mt7927-wifi-04` | Populate EHT 320MHz MCS map in starec |
| 6 | `mt7927-wifi-05` | Advertise EHT 320MHz for 6GHz |
| 7 | `mt7927-wifi-06` | Add MT7927 chip ID helpers |
| 8 | `mt7927-wifi-07` | Add MT7927 firmware paths |
| 9 | `mt7927-wifi-08` | Use irqmap for chip-specific interrupts |
| 10 | `mt7927-wifi-09` | Add chip-specific DMA configuration |
| 11 | `mt7927-wifi-10` | Add MT7927 hardware initialization |
| 12 | `mt7927-wifi-11` | Fix bandidx for stable 5GHz/6GHz |
| 13 | `mt7927-wifi-12` | Disable ASPM and runtime PM for MT7927 |
| 14 | `mt7927-wifi-13` | Enable MT7927 PCI device IDs |
| 15 | `mt7927-wifi-14` | Fix reported TX power (always 3 dBm) |
| 16 | `mt7927-wifi-15` | Add missing HE AP PHY capabilities |
| 17 | `mt7927-wifi-16` | Add STA_REC_MURU TLV for AP mode |
| 18 | `mt7927-wifi-17` | Add STA_REC_TX_PROC TLV |
| 19 | `mt7927-wifi-18` | Fix TX power reporting in AP mode |
| 20 | `mt7927-wifi-19` | Add STA fallback recovery in TX free path |
| 21 | `mt7927-wifi-compat` | kzalloc_flex compat for pre-7.0 kernels |
| 22 | `mt7921-fix-null-pointer` | **Fix NULL pointer in channel switch beacon** |

### Bluetooth Patches (btusb/btmtk driver)

| # | Patch | Description |
|---|-------|-------------|
| 1 | `mt6639-bt-01` | Add MT6639/MT7927 Bluetooth support |
| 2 | `mt6639-bt-02` | Fix ISO interface for single alt setting |
| 3-8 | `mt6639-bt-03` to `08` | Device IDs for ASUS, Lenovo, Gigabyte, MSI, TP-Link |
| 9 | `mt6639-bt-09` | Add MT7902 Bluetooth support |
| 10 | `mt6639-bt-compat` | kmalloc_obj compat for pre-7.0 kernels |

See `patches/*.md` for detailed descriptions of each patch.

## Known Issues

| Issue | Status | Workaround |
|-------|--------|------------|
| Elevated TX retransmissions at 320MHz | Firmware-controlled, not driver-fixable | None |
| BT USB device disappears after module reload | Firmware bug, requires full power cycle | Shut down, unplug PSU, wait 10s, power on |
| MLO (Multi-Link Operation) not supported | Planned | Disable MLO on router |
| mac_reset recovery not implemented | Planned | Reboot on firmware crash |
| 5/6 GHz authentication retries | WPA handshake may fail first attempt | `nmcli connection modify <ssid> connection.auth-retries 3` |
| Bluetooth rfkill soft-block after reboot | Common | `rfkill unblock bluetooth` |

## Troubleshooting

### DKMS not built for current kernel

```bash
sudo dkms install mediatek-mt7927/2.11
```

### Kernel module loading fails

```bash
dmesg | grep -iE 'mt76|mt7921|mt7925|btusb|btmtk'
```

### Firmware files missing

```bash
ls -la /usr/lib/firmware/mediatek/mt7927/
# Should contain:
#   BT_RAM_CODE_MT6639_2_1_hdr.bin
#   WIFI_MT6639_PATCH_MCU_2_1_hdr.bin
#   WIFI_RAM_CODE_MT6639_2_1.bin
```

### Check loaded modules

```bash
lsmod | grep -E 'mt76|btusb'
```

Expected: `mt7925e`, `mt7925_common`, `mt7921e`, `mt7921_common`, `mt792x_lib`, `mt76_connac_lib`, `mt76`, `btusb`, `btmtk`

## Upstream Status

| Submission | Status | Tracking |
|-----------|--------|----------|
| WiFi patches (linux-wireless@) | v4 sent (9 patches) | [jetm#15](https://github.com/jetm/mediatek-mt7927-dkms/issues/15) |
| BT driver patches (linux-bluetooth@) | v3 sent (8 patches) | [jetm#15](https://github.com/jetm/mediatek-mt7927-dkms/issues/15) |
| BT firmware (linux-firmware) | MR open (mt7927/ path) | [jetm#15](https://github.com/jetm/mediatek-mt7927-dkms/issues/15) |

Community tracking issue: [openwrt/mt76#927](https://github.com/openwrt/mt76/issues/927)

## References

- **DKMS Base Repository**: <https://github.com/jetm/mediatek-mt7927-dkms>
- **Community Tracking**: <https://github.com/openwrt/mt76/issues/927>
- **Blog Post**: [MT7927 WiFi: The Missing Piece](https://jetm.github.io/blog/posts/mt7927-wifi-the-missing-piece/)
- **BT Firmware MR**: <https://gitlab.com/kernel-firmware/linux-firmware/-/merge_requests/946>

## License

GPL-2.0-only

The DKMS base package and all patches are licensed under GPL-2.0-only. The kernel patches submitted to linux-wireless@ and linux-bluetooth@ are written by humans. The packaging scripts, test harness, and documentation use AI assistance.
