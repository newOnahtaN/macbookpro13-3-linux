# Palm rejection

libinput's built-in quirk for the Apple SPI keyboard needs `MatchVendor=0x05AC`, but applespi
reports vendor `0x0000`. So the keyboard was never tagged internal, and disable-while-typing never
paired it with the touchpad. `local-overrides.quirks` matches it by bus and name instead. Takes
effect at the next login. Check with `libinput quirks list /dev/input/eventN`.
