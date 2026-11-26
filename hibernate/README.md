# Hibernate

- **Swapfile** `/swapfile-hibernate`, 1.25× RAM, priority 10 in fstab. Ubuntu's own
  `/swap.img` is left alone.
- **Resume** settings: `resume=UUID=<root fs> resume_offset=<first extent>` on the kernel command
  line (`92-mbp-resume.cfg`), and `RESUME=` in initramfs-tools.
- **`HibernateMode=shutdown`:** a plain power-off after writing the image. ACPI S4 is poorly
  supported on Apple firmware.
- **`mbp-brcmfmac` sleep hook:** unbinds the Wi-Fi before sleep and binds it after. **Without
  it, every resume dies**, and the next boot misleadingly logs "Image not found (code -22)".
  This hook came from [xeeban/macbook-t1-linux](https://github.com/xeeban/macbook-t1-linux).
- **`mbp-nvme-cache` sleep hook:** turns the SSD's volatile write cache off around hibernate,
  because the kernel writes the image without a flush. Needs `nvme-cli`.
- **UPower:** hibernate at critical battery.
- **Suspend is masked** (optional, recommended). Real S3 breaks 5 GHz Wi-Fi until a reboot.

Requirements: ext4 root, kernel lockdown off (Secure Boot off).

Test: `sudo systemctl hibernate`, wait until it's off, press the power button. A successful
resume keeps the same boot ID (`cat /proc/sys/kernel/random/boot_id`).
