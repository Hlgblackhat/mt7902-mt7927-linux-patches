# MediaTek MT7902/MT7927 WiFi Fix for Linux

## Problem Description

The MediaTek MT7902 (WiFi 6E) and MT7927 (WiFi 7) wireless network adapters are **not supported in mainline Linux kernel** as of kernel 7.0. These chips require out-of-tree driver patches to the `mt76` driver family and Bluetooth firmware that have not yet been merged upstream.

Without the patches described in this document, the wireless card is detected by the kernel but the driver either fails to initialize or crashes with a NULL pointer dereference when receiving channel switch announcements from the access point.

---

## Hardware Details

| Component | Value |
|-----------|-------|
| **Laptop** | ASUS Vivobook X1605VA (X1605VA_X1605VA) |
| **BIOS** | X1605VA.313 (05/21/2025) |
| **WiFi Card** | MediaTek MT7902 802.11ax PCIe Wireless Network Adapter [Filogic 310] |
| **PCI ID** | `14c3:7902` |
| **Bluetooth USB ID** | `13d3:3579` (IMC Networks Wireless_Device) |
| **Distribution** | Fedora 44 |
| **Kernel** | 7.0.8-200.fc44.x86_64 |
| **DKMS Package** | mediatek-mt7927 v2.11 |

Hardware detection output:

```
$ lspci -nn | grep -i 14c3
0000:02:00.0 Network controller [0280]: MEDIATEK Corp. MT7902 802.11ax PCIe Wireless Network Adapter [Filogic 310] [14c3:7902]

$ lsusb | grep -i 13d3
Bus 001 Device 005: ID 13d3:3579 IMC Networks Wireless_Device
```

---

## The Original Crash

### Crash Details

The system experienced a kernel oops (NULL pointer dereference) captured by ABRT:

| Field | Value |
|-------|-------|
| **Crash Function** | `ieee80211_sta_process_chanswitch` |
| **Faulting Instruction** | `mt7921_channel_switch_rx_beacon+0x18/0xa0 [mt7921_common]` |
| **Fault Address** | `0x0000000000000000` (NULL pointer) |
| **Error Type** | `#PF: supervisor read access in kernel mode, not-present page` |
| **Process** | `kworker/u48:4` (PID 291273) |
| **Workqueue** | `events_unbound cfg80211_wiphy_work [cfg80211]` |
| **Kernel Taint** | `OOT_MODULE, UNSIGNED_MODULE` |

### Root Cause

The crash occurs in `mt7921_channel_switch_rx_beacon()` at `mt7921/main.c:1492-1506`:

```c
static void mt7921_channel_switch_rx_beacon(struct ieee80211_hw *hw,
                                            struct ieee80211_vif *vif,
                                            struct ieee80211_channel_switch *chsw)
{
    struct mt792x_dev *dev = mt792x_hw_dev(hw);
    struct mt792x_vif *mvif = (struct mt792x_vif *)vif->drv_priv;
    u16 beacon_interval = vif->bss_conf.beacon_int;

    if (cfg80211_chandef_identical(&chsw->chandef,
                                   &dev->new_ctx->def) &&   // <-- NULL dereference here
                                   chsw->count) {
        mod_timer(&mvif->csa_timer,
                  TU_TO_EXP_TIME(beacon_interval * chsw->count));
    }
}
```

The function dereferences `dev->new_ctx` without a NULL check. The `new_ctx` field (`struct ieee80211_chanctx_conf *`) in `struct mt792x_dev` is only set during channel context switching. When the AP sends a Channel Switch Announcement (CSA) via beacon frames and the driver has not yet established a channel context, `new_ctx` is NULL, causing the kernel panic.

### Call Trace

```
mt7921_channel_switch_rx_beacon+0x18/0xa0 [mt7921_common]
ieee80211_sta_process_chanswitch+0x61d/0xae0 [mac80211]
ieee80211_rx_mgmt_beacon+0x75f/0xd10 [mac80211]
ieee80211_iface_work+0x84/0x1f0 [mac80211]
cfg80211_wiphy_work+0x157/0x1f0 [cfg80211]
process_one_work+0x19b/0x3a0
worker_thread+0x1a6/0x310
kthread+0xe1/0x120
```

### Fix Applied

Add a NULL guard before dereferencing `dev->new_ctx`:

```c
static void mt7921_channel_switch_rx_beacon(struct ieee80211_hw *hw,
                                            struct ieee80211_vif *vif,
                                            struct ieee80211_channel_switch *chsw)
{
    struct mt792x_dev *dev = mt792x_hw_dev(hw);
    struct mt792x_vif *mvif = (struct mt792x_vif *)vif->drv_priv;
    u16 beacon_interval = vif->bss_conf.beacon_int;

    if (dev->new_ctx &&
        cfg80211_chandef_identical(&chsw->chandef,
                                   &dev->new_ctx->def) &&
        chsw->count) {
        mod_timer(&mvif->csa_timer,
                  TU_TO_EXP_TIME(beacon_interval * chsw->count));
    }
}
```

---

## The Complete Solution

### DKMS Package

The solution uses the DKMS (Dynamic Kernel Module Support) package from:

- **Repository**: <https://github.com/jetm/mediatek-mt7927-dkms>
- **Version**: 2.11
- **Author**: Javier Tia (Senior Systems Engineer)
- **License**: GPL-2.0-only

This package builds out-of-tree `btusb`/`btmtk` (Bluetooth) and `mt76` (WiFi) kernel modules with device ID and firmware patches not yet in mainline. It supports kernels 6.17+.

### Architecture Note: MediaTek Naming

MediaTek's naming is confusing. Here's the short version:

```
MT7927 = combo module on the motherboard (WiFi 7 + BT 5.4, Filogic 380)
  |- BT side:   internally MT6639, connects via USB
  |- WiFi side: architecturally MT7925, connects via PCIe

MT7902 = separate WiFi 6E chip (different product line, uses mt7921 driver)
  |- BT side:   variant 0x7902, connects via USB (ID 13d3:3579)
  |- WiFi side: PCI ID 14c3:7902, uses mt7921 driver family (connac2)
```

The DKMS package includes MT7902 support at zero cost because it shares the `mt76` dependency chain with MT7927/MT6639.

---

## Patches Applied

### WiFi Patches (mt76 driver)

#### 1. `mt7902-wifi-6.19.patch` - MT7902 WiFi 6E Support

Adds chip ID, PCI device ID, and driver compatibility entries for MediaTek MT7902 (WiFi 6E). MT7902 is architecturally compatible with the mt7921 driver family (connac2 generation). Key changes:

- Adds `is_mt7902()` chip ID helper
- Renames `is_mt7921()` to `is_connac2()` to encompass all connac2 chips (7961, 7922, 7920, 7902)
- Updates all `is_mt7921()` call sites to use `is_connac2()`
- Adds 0x7902 to `is_mt76_fw_txp()` TXP format switch

#### 2. `mt7927-wifi-01-fix-stale-pointer-comparisons-in-changev.patch`

Fixes stale pointer comparisons in `mt7925_change_vif_links()` error path.

#### 3. `mt7927-wifi-02-add-320mhz-bandwidth-to-bssrlmtlv.patch`

Adds missing `NL80211_CHAN_WIDTH_320` case to `bss_rlm_tlv()`. Without this, the driver sends `bw=0` (20MHz) to firmware when associated to a 320MHz BSS, causing complete data path failure.

#### 4. `mt7927-wifi-03-handle-320mhz-bandwidth-in-rxv-and-txs.patch`

Adds 320MHz bandwidth handling to RX vector (RXV) and TX status (TXS) parsing.

#### 5. `mt7927-wifi-04-populate-eht-320mhz-mcs-map-in-starec.patch`

Adds the missing `memcpy` for the 320MHz MCS/NSS map from station EHT capabilities to the MCU TLV.

#### 6. `mt7927-wifi-05-advertise-eht-320mhz-capabilities-for-6g.patch`

Advertises EHT 320MHz capabilities for the 6GHz band.

#### 7. `mt7927-wifi-06-add-mt7927-chip-id-helpers.patch`

Adds MT7927 chip ID helpers.

#### 8. `mt7927-wifi-07-add-mt7927-firmware-paths.patch`

Adds firmware path definitions for MT7927 WiFi firmware.

#### 9. `mt7927-wifi-08-use-irqmap-for-chip-specific-interrupt-h.patch`

Replaces hardcoded `MT_INT_RX_DONE_ALL` with per-chip `irq_map` for correct interrupt handling.

#### 10. `mt7927-wifi-09-add-chip-specific-dma-configuration.patch`

Introduces `struct mt792x_dma_config` to parameterize per-chip DMA differences.

#### 11. `mt7927-wifi-10-add-mt7927-hardware-initialization.patch`

Adds MT7927-specific hardware initialization for the Filogic 380 combo chip.

#### 12. `mt7927-wifi-11-fix-bandidx-for-stable-5ghz6ghz-operatio.patch`

Fixes band_idx assignment for stable 5GHz/6GHz operation.

#### 13. `mt7927-wifi-12-disable-aspm-and-runtime-pm-for-mt7927.patch`

Disables PCIe ASPM and runtime PM for MT7927.

#### 14. `mt7927-wifi-13-enable-mt7927-pci-device-ids.patch`

Enables MT7927 PCI device IDs in the device table.

#### 15. `mt7927-wifi-14-fix-reported-txpower-always-showing-3-db.patch`

Fixes reported TX power always showing 3 dBm.

#### 16. `mt7927-wifi-15-add-missing-he-ap-phy-capabilities.patch`

Adds missing HE AP PHY capabilities.

#### 17. `mt7927-wifi-16-add-starecmuru-tlv-for-ap-mode.patch`

Adds STA_REC_MURU TLV for AP mode.

#### 18. `mt7927-wifi-17-add-starectxproc-tlv.patch`

Adds STA_REC_TX_PROC TLV to configure the firmware TX engine per-client.

#### 19. `mt7927-wifi-18-fix-tx-power-reporting-in-ap-mode.patch`

Fixes TX power reporting in AP mode.

#### 20. `mt7927-wifi-19-add-sta-fallback-recovery-in-tx-free-pat.patch`

Adds STA fallback recovery in TX free path.

#### 21. `mt7927-wifi-compat-kzalloc_flex-for-pre-7.0-kernels.patch`

Compatibility fix for kernels < 7.0.

### Additional Fix: NULL Pointer in Channel Switch

#### `mt7921-fix-null-pointer-chanswitch.patch`

Fixes kernel panic when receiving Channel Switch Announcements from the AP. Adds NULL guard for `dev->new_ctx` in `mt7921_channel_switch_rx_beacon()`.

### Bluetooth Patches (btusb/btmtk driver)

#### 1. `mt6639-bt-01-add-mt6639-mt7927-bluetooth-support.patch`

Adds MT6639 (MT7927) Bluetooth support.

#### 2. `mt6639-bt-02-fix-iso-interface-setup-for-single-alt-s.patch`

Fixes ISO interface setup for devices with only a single alternate setting.

#### 3-8. Device ID patches for various motherboards (ASUS, Lenovo, Gigabyte, MSI, TP-Link)

#### 9. `mt6639-bt-09-add-mt7902-bluetooth-support.patch`

Adds MT7902 Bluetooth support. Adds USB device ID `13d3:3579` (IMC Networks/Azurewave) and hardware variant `0x7902`.

#### 10. `mt6639-bt-compat-kmalloc_obj-for-pre-7.0-kernels.patch`

Compatibility fix for kernels < 7.0.

---

## Step-by-Step Installation Instructions

### Prerequisites

- Kernel 6.17 or later
- DKMS installed
- Build tools: `make`, `gcc`, `python3`, `curl`
- Kernel headers for your running kernel

### Method 1: Build from Source

```bash
# 1. Clone the repository
git clone https://github.com/jetm/mediatek-mt7927-dkms.git
cd mediatek-mt7927-dkms

# 2. Download kernel source and driver firmware
make download

# 3. Extract and patch sources
make sources

# 4. Install DKMS tree and firmware
sudo make install

# 5. Register, build, and install the DKMS module
sudo dkms add mediatek-mt7927/2.11
sudo dkms build mediatek-mt7927/2.11
sudo dkms install mediatek-mt7927/2.11

# 6. Reload kernel modules
sudo modprobe -r mt7925e mt7921e btusb
sudo modprobe mt7925e
sudo modprobe btusb
```

### Method 2: Fedora RPM Package

```bash
# Build RPM
sudo dnf install rpm-build
make rpm

# Install
sudo dnf install rpmbuild/RPMS/noarch/mediatek-mt7927-dkms-*.rpm
```

### Method 3: Pre-built Release

Download the `.rpm` from the [latest release](https://github.com/jetm/mediatek-mt7927-dkms/releases/latest):

```bash
sudo dnf install ./mediatek-mt7927-dkms-*.rpm
```

### Applying the NULL Pointer Fix (After Installation)

If you experience kernel panics when your AP sends channel switch announcements, apply this additional fix:

```bash
# 1. Copy the patch to the DKMS source
sudo cp patches/mt7921-fix-null-pointer-chanswitch.patch /usr/src/mediatek-mt7927-2.11/mt76/

# 2. Apply the patch
cd /usr/src/mediatek-mt7927-2.11/mt76/
sudo patch -p1 < mt7921-fix-null-pointer-chanswitch.patch

# 3. Rebuild and reinstall
sudo dkms remove mediatek-mt7927/2.11 -k $(uname -r)
sudo dkms install mediatek-mt7927/2.11

# 4. Reload modules
sudo modprobe -r mt7925e mt7921e btusb
sudo modprobe mt7925e
sudo modprobe btusb
```

Or simply reboot after the DKMS reinstall.

---

## Verification

### Check DKMS Status

```bash
$ dkms status
mediatek-mt7927/2.11, 7.0.8-200.fc44.x86_64, x86_64: installed (Original modules exist)
```

### Check Module Information

```bash
$ modinfo mt7921_common
filename:       /lib/modules/7.0.8-200.fc44.x86_64/extra/mt7921-common.ko.xz
author:         Sean Wang <sean.wang@mediatek.com>
license:        Dual BSD/GPL
description:    MediaTek MT7921 core driver
depends:        mt76-connac-lib,mt792x-lib,cfg80211,mt76,mac80211
sig_id:         PKCS#7
signer:         DKMS module signing key

$ modinfo mt7925e
filename:       /lib/modules/7.0.8-200.fc44.x86_64/extra/mt7925e.ko.xz
license:        Dual BSD/GPL
description:    MediaTek MT7925E (PCIe) wireless driver
firmware:       mediatek/mt7927/WIFI_MT6639_PATCH_MCU_2_1_hdr.bin
firmware:       mediatek/mt7927/WIFI_RAM_CODE_MT6639_2_1.bin
alias:          pci:v000014C3d00007902sv*sd*bc*sc*i*
alias:          pci:v000014C3d00007927sv*sd*bc*sc*i*
alias:          pci:v000014C3d00006639sv*sd*bc*sc*i*
alias:          pci:v000014C3d00000738sv*sd*bc*sc*i*
```

### Quick Validation (< 30 seconds)

```bash
sudo ./test-driver.sh              # auto-detect interface
sudo ./test-driver.sh wlp2s0       # specify interface
```

### Long-Running Stability Test

```bash
sudo ./stability-test.sh                   # 8-hour test
sudo ./stability-test.sh -d 2h             # 2-hour test
sudo ./stability-test.sh -s 192.168.1.50   # with iperf3 server
```

### Verify WiFi is Working

```bash
# Check interface is up
ip link show

# Scan for networks
sudo iw dev <interface> scan | head -50

# Check connection
nmcli device wifi list
nmcli connection show --active

# Check capabilities
iw phy
iw dev <interface> link
```

### Verify Bluetooth is Working

```bash
# Check Bluetooth device is detected
lsusb | grep -iE '0489|13d3|0e8d'

# Check Bluetooth is not soft-blocked
rfkill list

# Unblock if needed
rfkill unblock bluetooth

# Test with bluetoothctl
bluetoothctl
[bluetooth]# power on
[bluetooth]# scan on
```

---

## Known Issues and Workarounds

### 1. TX Retransmissions Elevated

TX retransmission rate is elevated (~35% at 320MHz) compared to Windows baseline. This is firmware-controlled rate adaptation and retry logic, not driver-fixable.

**Tracking**: [Issue #26](https://github.com/jetm/mediatek-mt7927-dkms/issues/26)

### 2. Bluetooth USB Device Disappears After Module Reload

The MT6639 BT firmware can lock up during module reload or DKMS upgrade, causing the USB device to vanish from `lsusb`. This persists across reboots and affects all OSes (Linux and Windows).

**Workaround**: Shut down completely, unplug the PSU cable (or switch off at the back), wait at least 10 seconds, then power back on. A regular reboot is NOT sufficient. A CMOS reset also works.

**Tracking**: [Issue #23](https://github.com/jetm/mediatek-mt7927-dkms/issues/23)

### 3. AP Mode Throughput Variability

AP mode throughput at 80 MHz varies with RF conditions (~295-570 Mbps vs ~700 Mbps on Windows). NetworkManager defaults to 20 MHz which drops to ~130 Mbps. Use hostapd for wider channels.

AP at 320 MHz on 6 GHz with Wi-Fi 7 clients (Intel BE200): ~1.96 Gbps at 1 m, ~770 Mbps at room distance, rate-control collapse to 6 Mbit/s under poor RF.

**Tracking**: [Issue #36](https://github.com/jetm/mediatek-mt7927-dkms/issues/36)

### 4. 5/6 GHz Authentication Retries

WPA handshake may fail on the first attempt on 5/6 GHz bands.

**Workaround**: Configure NetworkManager to retry automatically:

```bash
nmcli connection modify <ssid> connection.auth-retries 3
```

### 5. Bluetooth rfkill Soft-Block

Bluetooth may appear blocked after reboot.

**Workaround**:

```bash
rfkill unblock bluetooth
```

### 6. MLO (Multi-Link Operation) Not Supported

MLO is not included in the current package. If your router has MLO enabled, disable it to avoid disconnects.

**Tracking**: [Issue #25](https://github.com/jetm/mediatek-mt7927-dkms/issues/25)

### 7. mac_reset Recovery Not Implemented

Full DMA reinitialization on firmware crash is not yet implemented for MT7927. The `mac_reset` path returns `-EOPNOTSUPP`.

**Tracking**: [Issue #28](https://github.com/jetm/mediatek-mt7927-dkms/issues/28)

---

## Troubleshooting

### DKMS Not Built for Current Kernel

```bash
sudo dkms install mediatek-mt7927/2.11
```

### Kernel Module Loading Fails

Check `dmesg` for errors:

```bash
dmesg | grep -iE 'mt76|mt7921|mt7925|btusb|btmtk'
```

### Firmware Files Missing

Verify firmware is installed:

```bash
ls -la /usr/lib/firmware/mediatek/mt7927/
# Should contain:
#   BT_RAM_CODE_MT6639_2_1_hdr.bin
#   WIFI_MT6639_PATCH_MCU_2_1_hdr.bin
#   WIFI_RAM_CODE_MT6639_2_1.bin
```

### Check Loaded Modules

```bash
lsmod | grep -E 'mt76|btusb'
```

Expected modules: `mt7925e`, `mt7925_common`, `mt7921e`, `mt7921_common`, `mt792x_lib`, `mt76_connac_lib`, `mt76`, `btusb`, `btmtk`

---

## Upstream Tracking

| Submission | Status | Tracking |
|-----------|--------|----------|
| WiFi patches (linux-wireless@) | v4 sent (9 patches) | [Issue #15](https://github.com/jetm/mediatek-mt7927-dkms/issues/15) |
| BT driver patches (linux-bluetooth@) | v3 sent (8 patches) | [Issue #15](https://github.com/jetm/mediatek-mt7927-dkms/issues/15) |
| BT firmware (linux-firmware) | MR open (mt7927/ path) | [Issue #15](https://github.com/jetm/mediatek-mt7927-dkms/issues/15) |

Community tracking issue: [openwrt/mt76#927](https://github.com/openwrt/mt76/issues/927)

### Planned Follow-up Patches

- **MLO (Multi-Link Operation)** - Three targeted fixes verified in development but need more testing
- **mac_reset recovery** - Full DMA reinitialization on firmware crash

---

## References

- **DKMS Repository**: <https://github.com/jetm/mediatek-mt7927-dkms>
- **Community Tracking**: <https://github.com/openwrt/mt76/issues/927>
- **Blog Post**: [MT7927 WiFi: The Missing Piece](https://jetm.github.io/blog/posts/mt7927-wifi-the-missing-piece/)
- **BT Firmware MR**: <https://gitlab.com/kernel-firmware/linux-firmware/-/merge_requests/946>
- **NixOS Port**: <https://github.com/cmspam/mt7927-nixos>
- **Bazzite Port**: <https://github.com/samutoljamo/bazzite-mt7927>

---

## License

The DKMS package and all patches are licensed under **GPL-2.0-only**.

The kernel patches submitted to linux-wireless@ and linux-bluetooth@ are written by a human. The packaging scripts, test harness, and documentation use AI assistance (Claude).
