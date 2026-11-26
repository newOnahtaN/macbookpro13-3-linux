# Intel graphics mode

The Radeon Pro 460 hangs every few minutes under amdgpu, even with a reset quirk (see
[../docs/DEAD-ENDS.md](../docs/DEAD-ENDS.md)). This part makes the Intel GPU drive the screen
and never loads amdgpu.

- **`mbp-gpu-prefs intel`** writes Apple's `gpu-power-prefs` EFI variable (data `01 00 00 00`),
  the same one macOS uses. The firmware reads it only at a **full power-on**, not on a restart.
  Undo: `sudo mbp-gpu-prefs default`, or hold Option+Cmd+P+R at power-on.
- **`91-mbp-intel.cfg`** adds `modprobe.blacklist=amdgpu`.
- **`mbp-display-check.service`** runs before the login screen and waits 30 s for an i915 eDP
  panel. If none appears (say an NVRAM reset switched the firmware back to AMD), it re-asserts
  the Intel setting and reboots once into the hidden **SAFE graphics** entry (`nomodeset`), which
  `42_mbp_safe` adds to GRUB. It can't loop, because it does nothing under nomodeset.
- The installer also turns off GNOME's automatic brightness. In this mode GNOME reads the Touch
  Bar's light sensor and dims the screen to about 1% after a resume.

Brightness keys work through `gmux_backlight`. External displays are untested.
