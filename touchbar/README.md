# Touch Bar: four fixes for t1-touchbar

Install [AJ-dev-i60/t1-touchbar](https://github.com/AJ-dev-i60/t1-touchbar) first (DKMS
`apple-ib-drv`). Then `sudo ../install.sh touchbar` patches its `apple-touchbar.c` and rebuilds it.

| Bug | Symptom |
|---|---|
| No `.resume` callback | Bar dark after hibernate or sleep |
| Input handler left registered when unloaded while inactive | Kernel oops in `input_attach_handler`, then the keyboard dies |
| Resume path required a display interface (T1 has none) | Bar never restored on T1 |
| `appletb_set_tb_mode()` returned the byte count, not 0 | Every Touch Bar key is `KEY_UNKNOWN` after a wake |

Upstream [pull request #1](https://github.com/AJ-dev-i60/t1-touchbar/pull/1), by another 13,3 owner,
fixes bugs 1, 3 and 4 in a slightly different way. If it gets merged, the patch script
detects that and adds only the unload fix (bug 2).

- `patch-apple-touchbar.py` is idempotent: run it again and it only adds missing fixes.
- `apple-touchbar-fixes.diff` is the same change as a unified diff.

Both are GPL-2.0, like the driver. Verified on hardware: bar lit and keys working after
hibernate, and a safe unload/reload.

The installer also adds, only where missing: `skip_acpi_power=1`, a udev rule that sets the T1
to USB configuration 1 and turns autosuspend off, and a usbmuxd rule override (the stock rule
turns the T1 off).

**Never `modprobe -r apple_touchbar` with an unpatched driver.**
