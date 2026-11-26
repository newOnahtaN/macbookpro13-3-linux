# Wi-Fi (BCM43602): 5 GHz

Two things are needed, and the second is the one most guides miss.

1. **The calibration file** `/lib/firmware/brcm/brcmfmac43602-pcie.txt`, attachment 285753 from
   [kernel bugzilla 193121](https://bugzilla.kernel.org/show_bug.cgi?id=193121). It has the
   full 5 GHz calibration (`aa5g=3`, `pa5ga*`, `boardtype=0x073e`). The installer downloads it,
   checks those keys, and sets `macaddr=` to your Bluetooth address minus one. The real Wi-Fi MAC
   isn't readable from Linux, and any valid, unique MAC works.
2. **A regulatory domain:** `options cfg80211 ieee80211_regdom=XX`, plus `wifi-regdom.service`
   (`iw reg set XX`). With the world domain, every 5 GHz channel is passive-scan only, so no 5 GHz
   network ever shows up.

`brcmfmac.conf` sets `feature_disable=0x82000`, which wpa_supplicant 2.11 (Ubuntu 26.04) needs
(Launchpad bug 2124258).

Don't install a generic `clm_blob`; the "error -2" messages about it are harmless. Don't use
`fixed_regdom=1` either: it doesn't exist in Ubuntu's brcmfmac.

Result: about 500 Mbit/s on 5 GHz channel 157. Takes effect after a restart.
