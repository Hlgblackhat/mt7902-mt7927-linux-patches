# Patch: mt7927-wifi-compat-kzalloc_flex-for-pre-7.0-kernels.patch

**Size**: 1,216 bytes
**Category**: WiFi - Kernel Compatibility

## Description

Compatibility fix for kernels < 7.0. Linux 7.0 introduced `kzalloc_flex()` and family. This DKMS package extracts mt76 from kernel 7.0 tarball but is compiled against the host kernel (commonly 6.1 through 6.19.x).

## Key Changes

- Replaces `kzalloc_flex(*tid, reorder_buf, size)` with `kzalloc(struct_size(tid, reorder_buf, size), GFP_KERNEL)`
- `struct_size` has existed since kernel 5.x
- Behavior is identical to upstream `kzalloc_flex` expansion

## Files Modified

- `mt76/agg-rx.c` - RX aggregation buffer allocation

## Attribution

Signed-off-by: Javier Tia <floss@jetm.me>
