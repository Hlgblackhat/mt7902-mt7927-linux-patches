# Patch: mt6639-bt-compat-kmalloc_obj-for-pre-7.0-kernels.patch

**Size**: 2,688 bytes
**Category**: Bluetooth - Kernel Compatibility

## Description

Compatibility fix for kernels < 7.0. This DKMS package extracts btusb.c and btmtk.c from kernel 7.0 tarball but is compiled against the host kernel (commonly 6.1 through 6.19.x).

## Key Changes

1. **kmalloc_obj / kzalloc_obj**: Replaces three call sites with `kmalloc()` / `kzalloc()` equivalents. These helpers only exist in kernel 7.0+.

2. **hci_discovery_active**: Drops the discovery_active check from `btusb_suspend()`. This function was exported for modules only in v7.0. Restores behavior from kernel < 7.0.

## Files Modified

- `btusb.c` - Three allocation sites and suspend function
- `btmtk.c` - One allocation site

## Attribution

Signed-off-by: Javier Tia <floss@jetm.me>
