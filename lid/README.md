# Lid

logind can't delay a lid action, so:
- `10-mac-lid.conf` makes closing the lid **lock** the screen right away;
- `mbp-lid-hibernate.service` polls the lid every 10 s and **hibernates once it has been closed
  for 5 minutes**. If the hibernate fails, it waits another full 5 minutes before trying again.

To change the delay, add `--delay SECONDS` to `ExecStart`. Log: `journalctl -t mbp-lid`.
Needs the hibernate part.
