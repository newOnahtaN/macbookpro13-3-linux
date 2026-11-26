# Ubuntu on the MacBookPro13,3 (15-inch, 2016, Touch Bar)

Fixes and setup that turn Ubuntu 26.04 on a **MacBookPro13,3** into a machine you can just use.
It covers graphics without crashes, hibernate, the lid, the Touch Bar after a wake, the
speakers, the microphone, 5 GHz Wi-Fi, and restarts that don't hang.

Everything here was worked out and tested on one machine in November 2026. Each fix is a small,
readable file, and the installer asks before every step.

| | Status | How |
|---|---|---|
| Graphics | ✅ stable | Screen runs on the Intel GPU; the AMD driver, which hangs, never loads |
| Battery | ✅ ~10 W saved | The idle AMD GPU is powered off through the gmux |
| Hibernate | ✅ | Dedicated swapfile, plus a Wi-Fi unbind hook (without it, the resume dies) |
| Lid | ✅ | Locks on close, hibernates after 5 minutes closed |
| Touch Bar | ✅ including after wake | 4 bug fixes for the t1-touchbar driver |
| Speakers | ✅ including after wake | davidjo's cs8409 driver, built against Ubuntu's kernel source |
| Microphone | ✅ | Works with the speaker driver; nothing extra needed |
| Wi-Fi 5 GHz | ✅ ~500 Mbit/s | Apple calibration file + a regulatory domain |
| Restart | ✅ | `reboot=pci` |
| Kernel updates | ✅ hands-off | Each new kernel gets one trial boot and a check, then becomes the default or is dropped |
| Palm rejection | ✅ | libinput quirk for the SPI keyboard |
| Real sleep (S3) | ❌ not used | Breaks 5 GHz Wi-Fi until a reboot; see [docs/DEAD-ENDS.md](docs/DEAD-ENDS.md) |
| External displays | ❓ untested | Probably wired to the AMD GPU, which this setup turns off |

## Tested on

- MacBookPro13,3: Radeon Pro 460 (`1002:67ef`, subsystem `106b:0160`), Intel HD 530, BCM43602 Wi-Fi
  (`14e4:43ba`), CS8409 audio (subsystem `0x106b3900`), T1 chip, Samsung SM961 SSD
- Ubuntu 26.04.1, kernel 7.0.0-44-generic, ext4 root, Secure Boot off, Linux only (no macOS)

Other 2016–2017 Touch Bar models (13,2, 14,2, 14,3) share some of this, mainly the Touch Bar,
Wi-Fi and hibernate hooks, but nothing here was tested on them. The 13,3 has two GPU variants;
this one is the Radeon Pro 460. The 455 (`106b:0166`) may behave differently.

## Install

```bash
git clone https://github.com/newOnahtaN/macbookpro13-3-linux
cd macbookpro13-3-linux
./install.sh --status                 # what's already in place (changes nothing)
sudo ./install.sh --dry-run --yes     # print every command it would run
sudo ./install.sh                     # go through each part, asking first
```

Or install single parts: `sudo ./install.sh wifi hibernate`. The parts, in order:

1. [**wifi**](wifi/README.md): the 5 GHz calibration file (downloaded from kernel bugzilla) and the regulatory domain
2. [**boot**](boot/README.md): `reboot=pci`, reboot on panic, hidden GRUB menu
3. [**intel-graphics**](intel-graphics/README.md): Intel GPU drives the screen; AMD driver blacklisted; automatic fallback to safe graphics
4. [**amd-gpu-off**](amd-gpu-off/README.md): cuts power to the idle AMD GPU (needs 3)
5. [**hibernate**](hibernate/README.md): swapfile, resume settings, Wi-Fi and SSD-cache hooks, hibernate at critical battery
6. [**lid**](lid/README.md): lock on close, hibernate after 5 minutes (needs 5)
7. [**touchbar**](touchbar/README.md): 4 fixes for [t1-touchbar](https://github.com/AJ-dev-i60/t1-touchbar), which you install first
8. [**speakers**](speakers/README.md): build [davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro) properly for Ubuntu; reload after wake
9. [**input**](input/README.md): palm rejection while typing
10. [**kernel-updates**](kernel-updates/README.md): trial-boot new kernels, check them, keep or drop them automatically; rebuilds the speaker driver

Every file it replaces is backed up as `<file>.bak-mbp-<date>`. After installing, do a **full
shut-down and power-on**: the Intel graphics switch only takes effect at a cold start.

## Things to know

- **Kernel updates:** with [kernel-updates](kernel-updates/README.md) installed there's nothing to
  do: each new kernel is tried once, checked, and kept or dropped, and you get a notification.
  Without it, run `sudo ./speakers/build-speaker-driver.sh` after every kernel update (the Touch
  Bar driver is DKMS and rebuilds itself), or the speakers go silent.
- **Kernel 7.3 OEM broke Wi-Fi** on this card (scan failures, never associates). 7.0 works.
- **If the screen ever stays black at boot** (for example after an NVRAM reset), wait about a
  minute. `mbp-display-check` restarts once into safe graphics by itself.
- **Undo the Intel graphics switch:** `sudo mbp-gpu-prefs default`, or hold Option+Cmd+P+R at power-on.
- **Logs:** `journalctl -t mbp-dgpu -t mbp-audio -t mbp-lid -t mbp-brcmfmac -t mbp-nvme-cache`,
  `/var/log/mbp-display-check.log` and `/var/log/mbp-kernel.log`.
- **Don't** reload the speaker driver from a `/usr/lib/systemd/system-sleep/` hook. It deadlocks
  the resume; see [docs/DEAD-ENDS.md](docs/DEAD-ENDS.md).

## What didn't work, and why

[docs/DEAD-ENDS.md](docs/DEAD-ENDS.md) covers the AMD GPU hangs, real S3 sleep, the
hibernate failures that look like "Image not found", and other dead ends. It's worth reading
before you try any of them yourself.

## Credits

This builds on work by others. Thank you:
- [AJ-dev-i60/t1-touchbar](https://github.com/AJ-dev-i60/t1-touchbar): the T1 Touch Bar driver
- [davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro): the speaker driver
- [xeeban/macbook-t1-linux](https://github.com/xeeban/macbook-t1-linux): the Wi-Fi unbind that makes hibernate work
- padkiller-syno ([macbook-t1-linux](https://github.com/padkiller-syno/macbook-t1-linux), [t1bridge#68](https://github.com/standardagents/t1bridge/issues/68)): the 13,3 sleep research
- kernel bugzilla [193121](https://bugzilla.kernel.org/show_bug.cgi?id=193121): the BCM43602 calibration file
- the [omarchy 13,3 GPU investigation](https://github.com/omacom/omarchy/pull/10141)

It was developed with the help of Claude (Anthropic), and tested on real hardware at every step.

## License

MIT ([LICENSE](LICENSE)), except [touchbar/](touchbar/): it patches a GPL-2.0 driver, so the
patch and patch script are GPL-2.0. The speaker build script downloads davidjo's GPL-2.0
driver; it is not redistributed here.

**No warranty.** This changes firmware variables, boot settings and kernel modules. Read each
part before you run it.
