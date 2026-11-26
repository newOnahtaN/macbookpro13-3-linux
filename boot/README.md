# Boot

`90-mbp-boot.cfg` goes in `/etc/default/grub.d/`, then run `update-grub`.
- `reboot=pci`: without it, a restart hangs at the end and needs the power button.
- `panic=10`: a kernel panic reboots after 10 s instead of hanging forever.
- The GRUB menu is hidden (`GRUB_TIMEOUT_STYLE=hidden`, `GRUB_TIMEOUT=1`). It still shows for
  5 s after a crash or forced restart (`GRUB_RECORDFAIL_TIMEOUT=5`). Press Esc while GRUB
  starts to see it.
