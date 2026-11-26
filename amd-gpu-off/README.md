# Power off the idle AMD GPU

In Intel mode the Radeon has no driver but stays fully powered, at about 60 °C idle. `mbp-dgpu off`:
1. checks that amdgpu isn't loaded, that the gmux display switch is on Intel, and that an Intel
   eDP panel is connected, and otherwise does nothing;
2. removes the Radeon's PCI functions (01:00.0 and its HDMI audio, 01:00.1);
3. writes the gmux discrete-power port `0x50`: 1, then 0. That's the same sequence the kernel's
   apple-gmux uses, sent through its debugfs interface so the driver's locking is respected.

Measured on battery: **26.8 W → 16.7 W**, GPU die 58 → 35 °C. CPU load also dropped a little, so
the real saving is somewhat under 10 W.

- `mbp-dgpu-off.service` powers it off at boot and back on (`ExecStop`) before every shutdown,
  so the firmware always finds the card in its normal state.
- `mbp-dgpu-resume.service` powers it off again after a hibernate, because hibernate is a real
  power cycle.
- `sudo mbp-dgpu status|on|off`. Log: `journalctl -t mbp-dgpu`.

Disable both services before switching back to AMD graphics.
