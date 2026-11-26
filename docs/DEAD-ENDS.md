# What didn't work, and what we learned

These are the dead ends from getting a MacBookPro13,3 stable, so you can skip them or pick them
up with better information.

## The AMD GPU (Radeon Pro 460) hangs

- **Symptom:** `ring gfx timeout` / `ring sdma0 timeout`, then a GPU reset, then eventually
  `GPU Recovery Failed: -22`. The screen freezes or goes black.
- **A quirk fixes part of it.** Adding the card to amdgpu's `vi_reset_quirks` table in `vi.c`
  makes it reset and POST at boot. Upstream (v7.3), the table holds only the Radeon Pro
  555/555X/560X. This card needs `{ 0x67ef, PCI_VENDOR_ID_APPLE, 0x0160, 0xc0 }`, and all four
  fields must match. VRAM then lands at the VBIOS location (`0xF400000000`), and resets recover
  instead of failing with `SMU load firmware failed`. The quirk was tested on 7.0, backported.
- **It still hangs every few minutes.** Overnight idle with the quirk: 16 spontaneous resets
  starting 5 minutes after boot, 14 recovered, then `Recovery Failed -22`. The root cause of the
  hangs is unknown.
- **Pinning MCLK to its top level** (omarchy PR 10141) reduced hangs for them, but still had
  unrecovered failures. Its author advises against relying on it.
- **A forced reset "succeeded" at driver level but killed the desktop:** a pink tint, then black,
  then `device lost from bus`.
- **What works:** don't use the AMD GPU at all. Set Apple's `gpu-power-prefs` firmware variable
  to Intel (data `01 00 00 00`, attributes 0x07), blacklist amdgpu, and let i915 drive the eDP
  panel. Kernel 7.0's EFI stub already calls `apple_set_os` for the 13,3, which is what makes the
  Intel GPU visible. The variable only takes effect after a full power-off.
- **Then cut the idle Radeon's power.** With no driver it sits in D0 at about 60 °C. The gmux
  (indexed, v4.0.29) can cut its rails: port `0x50` written with 1 then 0, the same sequence as
  apple-gmux's `gmux_set_discrete_state()`. apple-gmux's debugfs (`selected_port`,
  `selected_port_data`) lets you do that with the driver's locking. Remove PCI functions
  01:00.0 and 01:00.1 first. PEG0 has no hotplug or AER, so the link-down is silent. Measured on
  battery: 26.8 W to 16.7 W. vga_switcheroo can't do this here because only one GPU client is
  registered.

## Real sleep (S3)

Not used. padkiller-syno got S3 working on a 13,3 with the AMD driver loaded, and it takes all of
the following:
- `d3cold_allowed=0` on every PCI device, or it freezes entering S3;
- Thunderbolt bridges removed, plus ACPI `NHI0.SXFP` / `TRPE` calls through the out-of-tree
  `acpi_call` module, or the Alpine Ridge controllers are stuck after resume;
- the Touch Bar `ASOC.SOCW` ACPI calls plus a HID feature report;
- a speaker reload.

Even then, **5 GHz Wi-Fi fails after resume** (`ASSOC-REJECT status 16`) until a cold boot,
because the DSDT only power-cycles the Wi-Fi chip when it thinks macOS is running. Reloading
brcmfmac doesn't help. A charger plugged in during sleep also freezes that side's Thunderbolt.
Hibernate does a real power cycle, so none of this applies to it, and that's why this setup uses
"hibernate after 5 minutes with the lid closed" instead.

## Hibernate failing with "Image not found (code -22)"

This one cost the most time. Every real hibernate seemed to fail: the next boot logged
`PM: Image not found (code -22)`, while `test_resume` mode passed every time.
- **The message was misleading.** It came from the boot *after* a crashed resume. The resume
  attempt itself left no log at all; it had consumed the image and then died before userspace.
- **The cause was brcmfmac.** The Wi-Fi chip really loses power across hibernate, and the driver's
  restore path can't cope. The fix (from xeeban/macbook-t1-linux) is to unbind the Wi-Fi PCI
  device before any sleep and bind it again after. `modprobe -r` doesn't work, because
  NetworkManager holds the module.
- **Prove a resume worked** with a `system-sleep` post-hook that writes a timestamp and syncs. A
  successful resume keeps the same boot ID.
- **Also:** the kernel writes the image without a cache flush, and this SSD has a volatile write
  cache. The `mbp-nvme-cache` hook turns the cache off around hibernate. It wasn't the root
  cause, but it's cheap insurance.
- **Other gotchas:**
  - logind's `CanHibernate` says "no" to non-desktop sessions (polkit); as root it's fine.
  - `/sys/power/resume` accepts `MAJ:MIN:OFFSET` but ignores the offset; it has to come from
    `resume_offset=` on the command line.

## Speakers silent after a wake, and the hook that froze the resume

- The davidjo driver doesn't set up the CS8409 and its amps again after a resume.
- Unbinding and binding the HDA controller isn't enough: the second probe fails (`WARN` in
  `hda/common/bind.c`, `-22`, generic fallback). Unload and reload `snd_hda_codec_cs8409`
  between the unbind and the bind, and it works.
- **Never do that from `/usr/lib/systemd/system-sleep/`.** Those hooks run while `user.slice` is
  still frozen. Unbinding the codec waits, uninterruptibly, for PipeWire to close the PCM, and a
  frozen PipeWire never does. The result is a black screen with the Touch Bar lit, and a forced
  restart. Run it from a service ordered `After=hibernate.target` instead, as
  `speakers/mbp-audio-resume.service` does. Ubuntu's own `grub2-common.service` uses the same
  pattern.
- Build the driver against **Ubuntu's** kernel source (`linux-source-X.Y.Z`), not mainline.
  Ubuntu's `struct hda_multi_out` differs, and a mainline build crashes (davidjo issue #205).
- The mic level is low by design (davidjo's README says macOS amplifies it in software). In
  practice a voice measured about -28 dBFS, which is fine. GNOME's input meter under-reads; trust
  a recording, not the meter.

## Touch Bar dark, or keys dead, after a wake; oops on unload

Four bugs in t1-touchbar's `apple-touchbar.c`, all fixed in [touchbar/](../touchbar/). Three of
them were found independently in upstream PR #1:
1. No `.resume` callback. apple_ibridge forwards a normal resume to `.resume`, and the driver only
   had `.reset_resume`.
2. The input handler was left registered when the driver was unloaded while the bar was inactive.
   The next input device registration then oopsed in `input_attach_handler`, and the damage spread
   to the SPI keyboard thread. **After any input/HID oops, reboot right away.**
3. The resume path required a display interface, which the T1 doesn't have.
4. `appletb_set_tb_mode()` returned the USB byte count (1) instead of 0. After a suspend set the
   mode to OFF it stayed OFF, and every Touch Bar key became `KEY_UNKNOWN`.

Also:
- usbmuxd's stock udev rule sets the T1's USB configuration to 0, which turns off the Touch Bar
  and camera.
- GNOME's automatic brightness reads the Touch Bar's ambient light sensor and dims the screen to
  about 1% after a resume in Intel mode. Turn it off.

## Wi-Fi

- The NVRAM calibration file alone isn't enough. With the world regulatory domain (`00`), every
  5 GHz channel is passive-scan only, so no 5 GHz network ever appears. Set a country.
- `fixed_regdom=1`, from some guides, doesn't exist in Ubuntu's brcmfmac. It needs a patched
  driver, and on the stock one it stops the module loading.
- Don't install a generic `clm_blob`. For BCM43602 the CLM data is in the `.bin`, so the
  `clm_blob` / `txcap_blob` "error -2" messages are harmless.
- `feature_disable=0x82000` is needed with wpa_supplicant 2.11 (Launchpad bug 2124258).
- The real Wi-Fi MAC isn't readable from Linux. The installer uses the Bluetooth address minus
  one. Any valid, unique MAC works.
- Kernel 7.3 OEM: scans fail (`ret=-12`, then `-5`) and it never associates. Stay on 7.0.
