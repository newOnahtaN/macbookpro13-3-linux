# kernel-updates: take Ubuntu kernel updates without breaking anything

The speaker driver is built per kernel, a kernel jump (7.3) once broke Wi-Fi on this card, and a
hibernated session can't be woken by a different kernel. Pinning the kernel avoids all of that,
but then security fixes never take effect. This part replaces the pin with a **trial boot**.

## What happens on its own

1. Ubuntu installs a new kernel, usually through unattended upgrades.
2. Right after that apt run, `mbp-kernel prepare` (apt hook `99mbp-kernel`) builds the speaker
   driver for it. The Touch Bar driver is DKMS and builds by itself. It then marks the new kernel
   for **one** trial boot (`grub-reboot`, which is one-shot).
3. At the next real restart or power-on, the Mac starts the new kernel. About 30 s after the
   desktop appears, `mbp-kernel-check.service` checks:
   - **Wi-Fi:** connected, or at least scanning works (7.3's failure was failed scans);
   - **the screen:** an eDP panel connected (on i915 in Intel mode);
   - **the Touch Bar and speakers:** the patched modules are the ones loaded (only if those parts
     are installed);
   - **the kernel log:** no oops, BUG or call trace.

   **Pass:** the new kernel becomes the GRUB default, and a "Kernel updated" notification appears.
   **Fail:** a notification says what failed. Restart and you're back on the old kernel, which
   stayed the default. That kernel is never tried again (`sudo mbp-kernel retry <kver>` to override).
   **Hang or panic:** hold the power button. The trial was one-shot, so the old kernel starts.
   After two unfinished trials the kernel is marked failed.
4. **Hibernate is protected.** The sleep hook `mbp-kernel` makes the next power-on boot the
   kernel that hibernated, so a pending trial never costs you a hibernated session. The trial
   waits for the next real restart. The hook only writes the GRUB environment file, so it's safe
   in a sleep hook, unlike reloading audio (see [docs/DEAD-ENDS.md](../docs/DEAD-ENDS.md)).

The installer also offers to remove Ubuntu's HWE kernel meta packages
(`linux-generic-hwe-26.04` and `-24.04`), so you stay on the 7.0 series. It gets security fixes
for all of 26.04's life and never jumps to a new series like 7.3. `linux-generic` stays
installed. A trial would still protect you if you keep HWE.

## Commands

```bash
sudo mbp-kernel status            # running / known-good / pending trial / failed kernels
sudo mbp-kernel check --dry-run   # run the checks now, change nothing
sudo mbp-kernel retry <kver>      # forget a failure; trial that kernel at the next restart
```

Log: `/var/log/mbp-kernel.log`. State: `/var/lib/mbp-kernel/`.

## Files

| File | Installed at |
|---|---|
| `mbp-kernel` | `/usr/local/sbin/mbp-kernel` |
| `mbp-kernel-check.service` | `/etc/systemd/system/` (enabled) |
| `mbp-kernel.sleep` | `/usr/lib/systemd/system-sleep/mbp-kernel` |
| `99mbp-kernel` | `/etc/apt/apt.conf.d/99mbp-kernel` |
| `93-mbp-kernel.cfg` | `/etc/default/grub.d/` (`GRUB_DEFAULT=saved`) |
| `../speakers/build-speaker-driver.sh` | `/usr/local/sbin/mbp-speaker-build`, plus the pinned source tarball in `/usr/local/share/mbp-speakers/` |

`intel-graphics/42_mbp_safe` builds its SAFE-graphics entry for the known-good kernel, so the
fallback never points at a kernel that just failed.

## Tested

On the 13,3, by making the old 7.0.0-31 the "known-good" kernel so that 7.0.0-44 looked new:
- a real apt run armed the trial, and the trial passed and was promoted;
- fake `nmcli`/`iw` failing like 7.3 gave "FAILED: Wi-Fi: scanning fails", and the default was
  untouched;
- a trial that never finished booting was retried once, then marked failed;
- hibernate before and after, a lost hibernate, and suspend being ignored.

A real restart with it installed was verified. A real Ubuntu kernel update hadn't happened yet
when this was written.

## Undo

```bash
sudo systemctl disable mbp-kernel-check.service
sudo rm /etc/apt/apt.conf.d/99mbp-kernel /usr/lib/systemd/system-sleep/mbp-kernel /etc/default/grub.d/93-mbp-kernel.cfg
sudo update-grub
```
