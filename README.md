# MediaTek MT7902/MT7927 Linux Patches

Out-of-tree kernel patches to enable **MediaTek MT7902 (WiFi 6E)** and **MT7927 (WiFi 7)** wireless adapter support on Linux.

These chips are not supported in mainline Linux as of kernel 7.0. This repository documents the patches, crash analysis, and installation steps needed to get these adapters working.

## Supported Hardware

| Chip | WiFi | Bluetooth | PCI ID | USB ID |
|------|------|-----------|--------|--------|
| MT7902 | WiFi 6E | BT (variant 0x7902) | `14c3:7902` | `13d3:3579` |
| MT7927 | WiFi 7 | BT (MT6639) | `14c3:7927` | varies by OEM |

## Contents

- **`SOLUTION.md`** — Full crash analysis, root cause, and step-by-step installation guide
- **`patches/`** — Individual patch descriptions for WiFi (mt76) and Bluetooth (btusb/btmtk) drivers

## Quick Start

The patches are applied via the DKMS package from [jetm/mediatek-mt7927-dkms](https://github.com/jetm/mediatek-mt7927-dkms):

```bash
git clone https://github.com/jetm/mediatek-mt7927-dkms.git
cd mediatek-mt7927-dkms
make download && make sources
sudo make install
sudo dkms add mediatek-mt7927/2.11
sudo dkms build mediatek-mt7927/2.11
sudo dkms install mediatek-mt7927/2.11
```

See [SOLUTION.md](SOLUTION.md) for detailed instructions, verification steps, and known issues.

## Key Fixes

- MT7902 PCI device ID and chip ID support in mt76 driver
- MT7927 hardware initialization, DMA config, and interrupt handling
- 320MHz bandwidth support for WiFi 7
- NULL pointer dereference fix in channel switch beacon handling
- MT6639 Bluetooth support with device IDs for multiple OEMs
- Kernel compatibility fixes for pre-7.0 kernels

## Known Issues

- Elevated TX retransmissions at 320MHz (firmware-controlled)
- BT USB device may disappear after module reload (requires full power cycle)
- MLO (Multi-Link Operation) not yet supported
- mac_reset recovery not implemented for MT7927

See [SOLUTION.md](SOLUTION.md) for workarounds.

## Upstream Status

WiFi and BT patches have been submitted to linux-wireless@ and linux-bluetooth@ mailing lists. BT firmware MR is open on linux-firmware. See [SOLUTION.md](SOLUTION.md) for tracking links.

## License

GPL-2.0-only
