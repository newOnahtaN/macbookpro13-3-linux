#!/bin/bash
# Build and install the MacBook speaker driver (davidjo/snd_hda_macbookpro, pinned commit) for an
# Ubuntu kernel. Run it again after every kernel update; the module is per-kernel.
#   sudo ./build-speaker-driver.sh [--build-only] [kernel-version]   (default: the running kernel)
# --build-only builds and checks the module without installing it (no root needed).
# MBP_SRC_TARBALL=/path/to/the/pinned.tar.gz uses a local copy instead of downloading (still checksummed).
#   sudo ./build-speaker-driver.sh --fetch-only FILE   download and verify the pinned tarball to FILE, then stop
#   (kernel-updates/ keeps one so new kernels can be built without a network).
# Needs: the kernel headers, and Ubuntu's own kernel source for that version
#   sudo apt install linux-headers-<kver> linux-source-<X.Y.Z>
# Building against Ubuntu's source (not mainline) matters: Ubuntu's struct hda_multi_out differs,
# and a mainline-based build crashes (davidjo/snd_hda_macbookpro issue #205).
# The upstream installer script is NOT used; this replicates its Ubuntu >= 6.17 path by hand.
set -euo pipefail
COMMIT=1931615d723899f64b352e9e7ed2368c21c49728
SHA256=03126ea898cb422fc39af1fc96412121ce4bc884b9902fd24d57af3c588d4214
URL=https://codeload.github.com/davidjo/snd_hda_macbookpro/tar.gz/$COMMIT
BUILD_ONLY=
if [ "${1:-}" = --fetch-only ]; then
	[ -n "${2:-}" ] || { echo "usage: $0 --fetch-only FILE" >&2; exit 1; }
	T=$(mktemp); trap 'rm -f "$T"' EXIT
	curl -fsSL -o "$T" "$URL"
	echo "$SHA256  $T" | sha256sum -c --quiet || { echo "checksum mismatch, aborting" >&2; exit 1; }
	install -D -m 644 "$T" "$2"; echo "saved $2"; exit 0
fi
[ "${1:-}" = --build-only ] && { BUILD_ONLY=1; shift; }
KVER=${1:-$(uname -r)}
SRCVER=$(echo "$KVER" | sed -E 's/^([0-9]+\.[0-9]+\.[0-9]+).*/\1/')
TAR=/usr/src/linux-source-$SRCVER.tar.bz2
[ -n "$BUILD_ONLY" ] || [ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
[ -f "$TAR" ] || { echo "missing $TAR -- sudo apt install linux-source-$SRCVER" >&2; exit 1; }
# The source must be the same Ubuntu build as the kernel (e.g. 7.0.0-45.45 for 7.0.0-45-generic).
ABI=$(echo "$KVER" | sed -E 's/^[0-9.]+-([0-9]+)-.*/\1/')
SRCPKG=$(dpkg-query -W -f='${Version}' "linux-source-$SRCVER" 2>/dev/null || true)
[ "${SRCPKG#"$SRCVER"-}" != "$SRCPKG" ] && [ "$(echo "${SRCPKG#"$SRCVER"-}" | cut -d. -f1)" = "$ABI" ] ||
	{ echo "linux-source-$SRCVER is ${SRCPKG:-not installed}, not the -$ABI build -- sudo apt install linux-source-$SRCVER" >&2; exit 1; }
[ -d "/lib/modules/$KVER/build" ] || { echo "missing headers -- sudo apt install linux-headers-$KVER" >&2; exit 1; }
W=$(mktemp -d /tmp/mbp-speaker-build.XXXXXX); trap 'rm -rf "$W"' EXIT
if [ -n "${MBP_SRC_TARBALL:-}" ]; then cp "$MBP_SRC_TARBALL" "$W/src.tar.gz"
else echo "downloading davidjo/snd_hda_macbookpro at $COMMIT"; curl -fsSL -o "$W/src.tar.gz" "$URL"; fi
echo "$SHA256  $W/src.tar.gz" | sha256sum -c --quiet || { echo "checksum mismatch, aborting" >&2; exit 1; }
mkdir "$W/src"; tar -xzf "$W/src.tar.gz" -C "$W/src" --strip-components=1
cd "$W/src"
mkdir -p build
tar --strip-components=2 -xjf "$TAR" --directory=build/ "linux-source-$SRCVER/sound/hda"
H=build/hda
for m in "" common/ codecs/ codecs/cirrus/; do mv "$H/${m}Makefile" "$H/${m}Makefile.orig"; done
cp makefiles/Makefile "$H"; cp makefiles/Makefile_common "$H/common/Makefile"
cp makefiles/Makefile_codecs "$H/codecs/Makefile"; cp makefiles/Makefile_cirrus "$H/codecs/cirrus/Makefile"
for f in cirrus_apple.h patch_cirrus_boot84.h patch_cirrus_new84.h patch_cirrus_real84.h \
         patch_cirrus_hda_generic_copy.h patch_cirrus_real84_i2c.h; do cp "patch_cirrus/$f" "$H/codecs/cirrus/"; done
( cd "$H" && patch -b -p1 < ../../patch_cs8409.c.diff && patch -b -p1 < ../../patch_cs8409.h.diff )
make KERNELRELEASE="$KVER"
KO=$H/codecs/cirrus/snd-hda-codec-cs8409.ko
[ "$(modinfo -F vermagic "$KO" | cut -d' ' -f1)" = "$KVER" ] || { echo "vermagic mismatch" >&2; exit 1; }
if [ -n "$BUILD_ONLY" ]; then echo "build OK: $(modinfo -F vermagic "$KO")"; exit 0; fi
install -D -m 644 "$KO" "/lib/modules/$KVER/updates/codecs/cirrus/snd-hda-codec-cs8409.ko"
depmod -a "$KVER"
echo "installed: $(modinfo -n -k "$KVER" snd_hda_codec_cs8409)"
echo "takes effect at the next boot (or reload the HDA driver)"
