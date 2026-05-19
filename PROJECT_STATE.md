# Project Context & State

> Last updated: 2026-05-19
> Hardware: ASUS Vivobook X1605VA, MediaTek MT7902 WiFi 6E + BT
> Kernel: 7.0.8-200.fc44.x86_64 (Fedora 44)

---

## TL;DR

This repo provides an **automated installer** (`install.sh`) and **verification** (`verify.sh`) for enabling MediaTek MT7902/MT7927 WiFi + Bluetooth on Linux. The chips are not supported in mainline kernel as of 7.0. The solution uses DKMS with out-of-tree patches from [jetm/mediatek-mt7927-dkms](https://github.com/jetm/mediatek-mt7927-dkms) plus a custom NULL pointer fix.

**One-command install:** `sudo ./install.sh`

---

## What Was Done (Full History)

### 1. Original Problem
- **Hardware:** ASUS Vivobook X1605VA with MediaTek MT7902 (PCI ID `14c3:7902`)
- **Symptom:** Kernel panic (NULL pointer dereference) in `mt7921_channel_switch_rx_beacon()` when AP sends Channel Switch Announcements
- **Crash report:** `/var/spool/abrt/oops-2026-05-18-14:12:05-1302-0`
- **Root cause:** `dev->new_ctx` is NULL when CSA beacon arrives before channel context is established

### 2. The Fix
- **Patch:** `patches/mt7921-fix-null-pointer-chanswitch.patch`
- **Change:** Added NULL guard in `mt7921/main.c:1500`:
  ```c
  // Before (crashes):
  if (cfg80211_chandef_identical(&chsw->chandef, &dev->new_ctx->def) && chsw->count)
  
  // After (fixed):
  if (dev->new_ctx && cfg80211_chandef_identical(&chsw->chandef, &dev->new_ctx->def) && chsw->count)
  ```
- **Applied to:** DKMS source at `/usr/src/mediatek-mt7927-2.11/mt76/mt7921/main.c`
- **DKMS rebuilt:** `mediatek-mt7927/2.11` for kernel `7.0.8-200.fc44.x86_64`

### 3. Automation Created
- `install.sh` - Multi-distro automated installer (Fedora/Arch/Ubuntu)
- `verify.sh` - Post-installation verification (19 checks)
- `auto-check.sh` - Local daily checker for updates
- `setup-cron.sh` - One-command cron setup
- `.github/workflows/kernel-tracker.yml` - Weekly GitHub Actions tracker
- `.github/workflows/build-test.yml` - Build validation on push/PR

---

## File Inventory

| File | Purpose |
|------|---------|
| `install.sh` | Automated installer. Detects distro, installs deps, downloads sources, applies ALL patches (including NULL fix), builds DKMS, reloads modules, verifies |
| `verify.sh` | Checks 7 categories: DKMS status, loaded modules, WiFi interface, WiFi networks, Bluetooth, firmware files, kernel messages |
| `auto-check.sh` | Local checker. Compares current kernel vs latest stable, checks upstream DKMS repo for new commits, verifies driver URL. Use with cron |
| `setup-cron.sh` | Installs `auto-check.sh` as daily cron job at 8:00 AM |
| `SOLUTION.md` | Full crash analysis, root cause, all 31 patches documented, installation guide, known issues |
| `README.md` | Primary documentation. Quick start, manual install, patch inventory, troubleshooting |
| `patches/mt7921-fix-null-pointer-chanswitch.patch` | The custom NULL pointer fix |
| `patches/*.md` | Descriptions of each of the 31 patches applied |
| `.github/workflows/kernel-tracker.yml` | Runs weekly (Mon 6AM UTC). Creates GitHub issue if kernel/DKMS/URL changes detected |
| `.github/workflows/build-test.yml` | Runs on push/PR. Validates script syntax, file integrity, patch format |

---

## How the Automation Works

### GitHub Actions (automatic, no user action needed)

**kernel-tracker.yml** runs every Monday and:
1. Checks kernel.org for latest stable kernel version
2. Checks what kernel version the upstream DKMS repo targets (via PKGBUILD)
3. Checks jetm/mediatek-mt7927-dkms for new commits
4. Tests if the ASUS CDN driver download URL is responding
5. If ANY change is detected → creates a GitHub issue with the report
6. If an issue already exists → adds a comment with the new report

**build-test.yml** runs on every push/PR and:
1. Validates bash syntax of install.sh and verify.sh
2. Checks scripts are executable
3. Verifies required files exist
4. Checks patch format validity

### Local Auto-Check (optional, user-enabled)

Run `./setup-cron.sh` to install a daily cron job that:
1. Compares current DKMS kernel target vs latest stable kernel
2. Checks upstream DKMS repo for new commits
3. Tests driver URL availability
4. Checks local DKMS module status
5. Logs results to `auto-check.log`
6. Sends desktop notification if `--notify` flag is used

State is persisted in `.auto-check-state` to avoid duplicate notifications.

---

## What to Do When Events Occur

### Event 1: New kernel release detected

**Trigger:** kernel-tracker or auto-check reports "Kernel update available: X.Y → X.Z"

**Action needed:**
1. Check if the new kernel version is compatible with the current DKMS patches
2. If compatible: no action needed (DKMS rebuilds automatically on kernel update)
3. If incompatible:
   - Update `_mt76_kver` in the upstream DKMS repo's PKGBUILD
   - Test `make sources` to see if patches still apply
   - If patches fail: update line numbers in the patch files
   - Commit changes and push

**Commands:**
```bash
cd /home/haider/mt7902_work/mediatek-mt7927-dkms
# Update PKGBUILD _mt76_kver to new version
make download
make sources  # Check if patches apply cleanly
sudo ./install.sh  # Test full installation
./verify.sh  # Verify everything works
```

### Event 2: Upstream DKMS repo has new commits

**Trigger:** kernel-tracker reports "DKMS repo updated: abc1234 - fix XYZ"

**Action needed:**
1. Review the upstream commit: https://github.com/jetm/mediatek-mt7927-dkms/commits/main
2. If it includes patches we already have: no action needed
3. If it includes NEW patches that fix issues we have:
   - Pull the upstream repo: `cd /home/haider/mt7902_work/mediatek-mt7927-dkms && git pull`
   - Re-run `make sources` to regenerate patched source
   - Re-apply our custom NULL pointer fix if needed
   - Test with `sudo ./install.sh`

### Event 3: Driver URL broken

**Trigger:** kernel-tracker reports "Driver URL returned HTTP 404"

**Action needed:**
1. The driver ZIP is downloaded from ASUS CDN via a token API
2. The URL may have changed or the driver version updated
3. Check the ASUS support page for the ROG Crosshair X870E Hero for the latest driver
4. Update `download-driver.sh` with the new filename/URL
5. Test with `make download`

### Event 4: Build fails with new kernel

**Trigger:** build-test.yml fails or `dkms build` errors

**Action needed:**
1. Check the build log: `/var/lib/dkms/mediatek-mt7927/2.11/build/make.log`
2. Common issues:
   - Kernel API changes (function signatures, struct fields)
   - Patch line numbers shifted
   - New kernel symbols not available
3. Fix the affected patch files or add compat headers
4. Test locally before committing

---

## Key Decisions & Rationale

### Why DKMS instead of mainline patches?
- MT7902/MT7927 are not in mainline kernel yet
- DKMS allows the driver to be built for any kernel version without modifying the kernel source
- When patches are merged upstream, DKMS becomes unnecessary

### Why a wrapper repo instead of forking jetm?
- Keeps our custom patches (NULL fix) separate from the upstream codebase
- Easier to pull upstream updates without merge conflicts
- Our repo documents the full solution including crash analysis

### Why install.sh instead of manual steps?
- 31 patches to apply, easy to miss one
- Multi-distro support (Fedora/Arch/Ubuntu)
- Ensures the NULL pointer fix is always applied
- Reduces installation from ~15 manual steps to 1 command

### Why the NULL pointer fix wasn't upstreamed yet
- The fix is trivial (1 line change) but needs to be submitted to linux-wireless@ mailing list
- The upstream DKMS repo (jetm) may accept it as a PR
- For now, it's applied as a custom patch in our installer

---

## Hardware Details

| Component | Value |
|-----------|-------|
| Laptop | ASUS Vivobook X1605VA (X1605VA_X1605VA) |
| BIOS | X1605VA.313 (05/21/2025) |
| WiFi Card | MediaTek MT7902 802.11ax PCIe [Filogic 310] |
| WiFi PCI ID | `14c3:7902` |
| Bluetooth USB ID | `13d3:3579` (IMC Networks Wireless_Device) |
| Distribution | Fedora 44 |
| Kernel | 7.0.8-200.fc44.x86_64 |
| DKMS Version | mediatek-mt7927 v2.11 |

### Supported PCI IDs (from DKMS)
- `14c3:7902` - MT7902 (this machine)
- `14c3:7927` - MT7927
- `14c3:6639` - MT7927 (Foxconn/Azurewave)
- `14c3:0738` - AMD RZ738 / MediaTek MT7927

### Supported BT USB IDs
- `13d3:3579` - MT7902 BT (this machine)
- `0489:e13a` - MT7927 BT (ASUS)
- `0489:e10f` - MT7927 BT (Gigabyte)
- `0489:e110` - MT7927 BT (MSI)
- `0489:e0fa` - MT7927 BT (Lenovo)
- `0489:e116` - MT7927 BT (TP-Link)
- `13d3:3588` - MT7927 BT (ASUS ProArt)

---

## Patch Inventory (31 patches + 1 custom fix)

### WiFi Patches (mt76 driver) - 21 patches
1. `mt7902-wifi-6.19.patch` - MT7902 WiFi 6E support (chip ID, PCI ID, is_connac2())
2. `mt7927-wifi-01` - Fix stale pointer comparisons in changev
3. `mt7927-wifi-02` - Add 320MHz bandwidth to BSS RLM TLV
4. `mt7927-wifi-03` - Handle 320MHz in RXV and TXS
5. `mt7927-wifi-04` - Populate EHT 320MHz MCS map in starec
6. `mt7927-wifi-05` - Advertise EHT 320MHz for 6GHz
7. `mt7927-wifi-06` - Add MT7927 chip ID helpers
8. `mt7927-wifi-07` - Add MT7927 firmware paths
9. `mt7927-wifi-08` - Use irqmap for chip-specific interrupts
10. `mt7927-wifi-09` - Add chip-specific DMA configuration
11. `mt7927-wifi-10` - Add MT7927 hardware initialization
12. `mt7927-wifi-11` - Fix bandidx for stable 5GHz/6GHz
13. `mt7927-wifi-12` - Disable ASPM and runtime PM for MT7927
14. `mt7927-wifi-13` - Enable MT7927 PCI device IDs
15. `mt7927-wifi-14` - Fix reported TX power (always 3 dBm)
16. `mt7927-wifi-15` - Add missing HE AP PHY capabilities
17. `mt7927-wifi-16` - Add STA_REC_MURU TLV for AP mode
18. `mt7927-wifi-17` - Add STA_REC_TX_PROC TLV
19. `mt7927-wifi-18` - Fix TX power reporting in AP mode
20. `mt7927-wifi-19` - Add STA fallback recovery in TX free path
21. `mt7927-wifi-compat` - kzalloc_flex compat for pre-7.0 kernels

### Bluetooth Patches (btusb/btmtk) - 10 patches
1. `mt6639-bt-01` - Add MT6639/MT7927 Bluetooth support
2. `mt6639-bt-02` - Fix ISO interface for single alt setting
3. `mt6639-bt-03` - Device ID for ASUS ROG Crosshair X870E
4. `mt6639-bt-04` - Device ID for Lenovo Legion Pro 7
5. `mt6639-bt-05` - Device ID for Gigabyte Z790 Aorus
6. `mt6639-bt-06` - Device ID for MSI X870E Ace
7. `mt6639-bt-07` - Device ID for TP-Link Archer TBE550E
8. `mt6639-bt-08` - Device ID for ASUS X870E ProArt
9. `mt6639-bt-09` - Add MT7902 Bluetooth support
10. `mt6639-bt-compat` - kmalloc_obj compat for pre-7.0 kernels

### Custom Fix - 1 patch
1. `mt7921-fix-null-pointer-chanswitch.patch` - Fix NULL pointer in channel switch beacon

---

## Known Issues

| Issue | Status | Workaround |
|-------|--------|------------|
| Elevated TX retransmissions at 320MHz | Firmware-controlled | None |
| BT USB disappears after module reload | Firmware bug | Full power cycle (unplug PSU 10s) |
| MLO not supported | Planned | Disable MLO on router |
| mac_reset not implemented | Planned | Reboot on firmware crash |
| 5/6 GHz auth retries | WPA handshake may fail first time | `nmcli connection modify <ssid> connection.auth-retries 3` |
| BT rfkill soft-block after reboot | Common | `rfkill unblock bluetooth` |

---

## Upstream Tracking Links

- **DKMS Base Repo:** https://github.com/jetm/mediatek-mt7927-dkms
- **WiFi Patches (linux-wireless@):** v4 sent, tracking at [jetm#15](https://github.com/jetm/mediatek-mt7927-dkms/issues/15)
- **BT Patches (linux-bluetooth@):** v3 sent, tracking at [jetm#15](https://github.com/jetm/mediatek-mt7927-dkms/issues/15)
- **BT Firmware (linux-firmware):** MR open, tracking at [jetm#15](https://github.com/jetm/mediatek-mt7927-dkms/issues/15)
- **Community Tracking:** https://github.com/openwrt/mt76/issues/927
- **Blog Post:** https://jetm.github.io/blog/posts/mt7927-wifi-the-missing-piece/

---

## Verification Results (Last Known Good)

```
DKMS Status: mediatek-mt7927/2.11, 7.0.8-200.fc44.x86_64, x86_64: installed
WiFi Interface: wlo1 (UP)
WiFi Networks: 18+ detected
Bluetooth: Controller 60:FF:9E:AC:E3:D7 ASUS_Vivobook [default]
Firmware: All 3 files present in /usr/lib/firmware/mediatek/mt7927/
Kernel Messages: No errors
```

---

## Quick Reference Commands

```bash
# Install on a new system
git clone https://github.com/Hlgblackhat/mt7902-mt7927-linux-patches.git
cd mt7902-mt7927-linux-patches
sudo ./install.sh

# Verify everything works
./verify.sh

# Check for updates manually
./auto-check.sh

# View DKMS build logs
tail -50 /var/lib/dkms/mediatek-mt7927/2.11/build/make.log

# Check kernel messages for driver
dmesg | grep -iE 'mt7921|mt7925|btusb'

# Reload modules after changes
sudo modprobe -r mt7925e mt7921e btusb
sudo modprobe mt7925e btusb

# Uninstall DKMS
sudo dkms remove mediatek-mt7927/2.11 -k $(uname -r)
```

---

## License

GPL-2.0-only
