# Speakers and microphone

Stock `snd_hda_codec_cs8409` doesn't drive Apple's speaker amps.
[davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro) does.

- **`build-speaker-driver.sh`** downloads a pinned commit (sha256-checked) and builds it against
  **Ubuntu's own kernel source** (`linux-source-X.Y.Z`). A mainline-based build crashes on
  Ubuntu (davidjo issue #205). It replicates the upstream installer's Ubuntu path by hand.
  `--build-only` builds without installing.
- **Re-run it after every kernel update**, or the speakers go silent.
- **`mbp-audio-resume.service`** reloads the driver after every wake, because the driver doesn't
  set the amps up again. It must run as a service after the sleep target, **not** as a
  `system-sleep` hook: there it deadlocks the resume, since PipeWire is still frozen.
  Upstream has open pull requests that fix this inside the driver (davidjo #198, #220, #228; see
  issue #177). Once one is merged, this service is no longer needed.
- **The microphone** works as-is, at a normal level (a voice measured about -28 dBFS). GNOME's
  input meter barely moves, so check a recording instead.

These speakers are known to be fragile: test at low volume first.
