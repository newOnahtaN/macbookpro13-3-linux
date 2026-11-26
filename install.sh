#!/bin/bash
# Step-by-step installer for the MacBookPro13,3 (15", 2016) fixes in this repo.
#
#   sudo ./install.sh                 go through every part, asking before each one
#   sudo ./install.sh wifi speakers   only the parts you name
#   ./install.sh --status             show what is already installed (no root needed)
#   sudo ./install.sh --dry-run ...   print every command instead of running it
#   --yes                             answer yes to every question (not recommended)
#   --reinstall                       redo parts that already look installed (default: skip them)
#
# Parts, in the recommended order:
#   wifi boot intel-graphics amd-gpu-off hibernate lid touchbar speakers input kernel-updates
#
# Every file it replaces is backed up next to the original as <name>.bak-mbp-<date>.
# Read each part's README before running it. Nothing here touches the EFI partition.
set -uo pipefail
cd "$(dirname "$(readlink -f "$0")")" || exit 1
HERE=$PWD
STAMP=$(date +%Y%m%d-%H%M%S)
DRY= YES= STATUS= REINSTALL= NEED_GRUB= NEED_INITRAMFS= NOTES=()
PARTS_ALL=(wifi boot intel-graphics amd-gpu-off hibernate lid touchbar speakers input kernel-updates)
PARTS=()
for a in "$@"; do
	case "$a" in
	--dry-run) DRY=1 ;;
	--yes) YES=1 ;;
	--status) STATUS=1 ;;
	--reinstall) REINSTALL=1 ;;
	-h|--help) sed -n '2,17p' "$0"; exit 0 ;;
	*) PARTS+=("$a") ;;
	esac
done
[ ${#PARTS[@]} -gt 0 ] || PARTS=("${PARTS_ALL[@]}")

say()  { printf '\n\033[1m== %s\033[0m\n' "$*"; }
info() { printf '   %s\n' "$*"; }
warn() { printf '   \033[33mWARNING:\033[0m %s\n' "$*"; }
note() { NOTES+=("$*"); }
run()  { printf '   + %s\n' "$*"; [ -n "$DRY" ] || "$@"; }
ask()  {
	[ -n "$YES" ] && return 0
	local r; read -r -p "   $1 [y/N] " r </dev/tty; [[ $r =~ ^[Yy] ]]
}
# put SRC DEST MODE: install a file, backing up a different existing one
put() {
	local src=$1 dst=$2 mode=${3:-644}
	if [ -e "$dst" ] && cmp -s "$src" "$dst"; then info "unchanged: $dst"; return 0; fi
	[ -e "$dst" ] && run cp -a "$dst" "$dst.bak-mbp-$STAMP"
	run install -D -m "$mode" "$src" "$dst"
}
# putstr DEST MODE <<< content
putstr() {
	local t; t=$(mktemp); cat > "$t"; put "$t" "$1" "${2:-644}"; rm -f "$t"
}
pci_has() { grep -qsx "0x$1" /sys/bus/pci/devices/*/vendor 2>/dev/null &&
	for d in /sys/bus/pci/devices/*; do
		[ "$(cat "$d/vendor")" = "0x$1" ] && [ "$(cat "$d/device")" = "0x$2" ] && return 0
	done; return 1; }

# ---------------------------------------------------------------- status checks
st_wifi()           { [ -e /lib/firmware/brcm/brcmfmac43602-pcie.txt ] && grep -qs ieee80211_regdom /etc/modprobe.d/cfg80211.conf; }
st_boot()           { [ -e /etc/default/grub.d/90-mbp-boot.cfg ] || grep -qs 'reboot=pci' /etc/default/grub.d/*.cfg; }
st_intel-graphics() { grep -qs 'modprobe.blacklist=amdgpu' /proc/cmdline && [ -x /usr/local/sbin/mbp-display-check ]; }
st_amd-gpu-off()    { systemctl is-enabled -q mbp-dgpu-off.service 2>/dev/null; }
st_hibernate()      { grep -qs 'resume_offset=' /proc/cmdline && [ -x /usr/lib/systemd/system-sleep/mbp-brcmfmac ]; }
st_lid()            { systemctl is-enabled -q mbp-lid-hibernate.service 2>/dev/null; }
st_touchbar()       { grep -qs inp_handler_registered /usr/src/apple-ib-drv-*/apple-touchbar.c; }
st_speakers()       { [ -n "$(find /lib/modules/"$(uname -r)"/updates -name 'snd-hda-codec-cs8409.ko*' 2>/dev/null)" ] &&
                      systemctl is-enabled -q mbp-audio-resume.service 2>/dev/null; }
st_input()          { grep -qs 'Apple SPI Keyboard' /etc/libinput/local-overrides.quirks; }
st_kernel-updates() { systemctl is-enabled -q mbp-kernel-check.service 2>/dev/null; }

if [ -n "$STATUS" ]; then
	echo "Model: $(cat /sys/class/dmi/id/product_name 2>/dev/null)   kernel: $(uname -r)"
	for p in "${PARTS_ALL[@]}"; do
		if "st_$p"; then printf '  %-15s installed\n' "$p"; else printf '  %-15s not installed\n' "$p"; fi
	done
	exit 0
fi

# ---------------------------------------------------------------- preflight
[ "$(id -u)" = 0 ] || [ -n "$DRY" ] || { echo "run with sudo (or use --dry-run / --status)" >&2; exit 1; }
MODEL=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
if [ "$MODEL" != "MacBookPro13,3" ]; then
	warn "this is a $MODEL, not a MacBookPro13,3. Everything here was tested only on a 13,3."
	ask "Continue anyway?" || exit 1
fi
. /etc/os-release
[ "${VERSION_ID:-}" = 26.04 ] || warn "tested on Ubuntu 26.04 only; this is ${PRETTY_NAME:-unknown}."
REAL_USER=${SUDO_USER:-}

# ---------------------------------------------------------------- parts
part_wifi() {
	pci_has 14e4 43ba || { info "no BCM43602 Wi-Fi found; skipping"; return; }
	info "5 GHz Wi-Fi: Apple calibration file (NVRAM) + a regulatory domain."
	local fw=/lib/firmware/brcm/brcmfmac43602-pcie.txt
	if [ -e "$fw" ] && ! ask "$fw already exists. Replace it?"; then
		info "keeping the existing $fw"
	else
		local t; t=$(mktemp -d)
		run curl -fsSL -o "$t/nvram.txt" "https://bugzilla.kernel.org/attachment.cgi?id=285753"
		if [ -z "$DRY" ]; then
			grep -q 'boardtype=0x073e' "$t/nvram.txt" && grep -q '^aa5g=' "$t/nvram.txt" ||
				{ warn "the download doesn't look like the 43602 NVRAM file; skipping it"; rm -rf "$t"; return; }
			local bt mac
			bt=$(bluetoothctl list 2>/dev/null | awk '/^Controller/ {print $2; exit}')
			if [[ $bt =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]]; then
				# Bluetooth address minus one: unique and stable (the real Wi-Fi MAC isn't readable)
				mac=$(printf '%012x' $(( 0x${bt//:/} - 1 )) | sed 's/../&:/g; s/:$//')
			else
				mac=$(printf '02:%02x:%02x:%02x:%02x:%02x' $((RANDOM%256)) $((RANDOM%256)) $((RANDOM%256)) $((RANDOM%256)) $((RANDOM%256)))
			fi
			sed -i "s/^macaddr=.*/macaddr=$mac/" "$t/nvram.txt"
			info "Wi-Fi MAC address set to $mac"
		fi
		put "$t/nvram.txt" "$fw"
		rm -rf "$t"
	fi
	local cc=${MBP_WIFI_COUNTRY:-}
	if [ -z "$cc" ] && [ -z "$YES" ]; then read -r -p "   Two-letter country code for Wi-Fi rules [US]: " cc </dev/tty; fi
	cc=$(echo "${cc:-US}" | tr a-z A-Z)
	[[ $cc =~ ^[A-Z]{2}$ ]] || { warn "bad country code '$cc'; using US"; cc=US; }
	putstr /etc/modprobe.d/cfg80211.conf <<< "options cfg80211 ieee80211_regdom=$cc"
	put wifi/brcmfmac.conf /etc/modprobe.d/brcmfmac.conf
	sed "s/@CC@/$cc/" wifi/wifi-regdom.service | putstr /etc/systemd/system/wifi-regdom.service
	run systemctl daemon-reload; run systemctl enable wifi-regdom.service
	note "Wi-Fi: takes effect after a restart."
}

part_boot() {
	info "Restart fix (reboot=pci), reboot-on-panic, and a hidden GRUB menu."
	put boot/90-mbp-boot.cfg /etc/default/grub.d/90-mbp-boot.cfg; NEED_GRUB=1
}

part_intel-graphics() {
	info "Runs the screen on the Intel GPU and never loads the AMD driver (it hangs on this Mac)."
	info "This writes Apple's gpu-power-prefs firmware variable. Undo: 'sudo mbp-gpu-prefs default',"
	info "or hold Option+Cmd+P+R at power-on. It takes effect only after a FULL power-off."
	warn "external displays are untested in this mode."
	ask "Switch to Intel graphics?" || return
	put intel-graphics/mbp-gpu-prefs /usr/local/sbin/mbp-gpu-prefs 755
	# keep a record of the original firmware value, once
	[ -e /var/lib/mbp/gpu-power-prefs.orig ] || [ -n "$DRY" ] ||
		{ mkdir -p /var/lib/mbp; /usr/local/sbin/mbp-gpu-prefs show > /var/lib/mbp/gpu-power-prefs.orig 2>&1; }
	run /usr/local/sbin/mbp-gpu-prefs intel
	put intel-graphics/91-mbp-intel.cfg /etc/default/grub.d/91-mbp-intel.cfg
	put intel-graphics/42_mbp_safe /etc/grub.d/42_mbp_safe 755
	put intel-graphics/mbp-display-check /usr/local/sbin/mbp-display-check 755
	put intel-graphics/mbp-display-check.service /etc/systemd/system/mbp-display-check.service
	run systemctl daemon-reload; run systemctl enable mbp-display-check.service
	NEED_GRUB=1
	if [ -n "$REAL_USER" ]; then
		# GNOME maps the Touch Bar's light sensor to the gmux backlight and dims the screen to ~1%
		run sudo -u "$REAL_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$REAL_USER")/bus" \
			gsettings set org.gnome.settings-daemon.plugins.power ambient-enabled false
	fi
	note "Intel graphics: shut down fully (not restart), then power on."
}

part_amd-gpu-off() {
	info "Cuts power to the idle AMD GPU in Intel mode (measured ~27 W -> ~17 W on battery)."
	[ -e /etc/default/grub.d/91-mbp-intel.cfg ] || grep -qs 'blacklist=amdgpu' /etc/default/grub.d/*.cfg ||
		{ warn "needs intel-graphics first; skipping"; return; }
	put amd-gpu-off/mbp-dgpu /usr/local/sbin/mbp-dgpu 755
	put amd-gpu-off/mbp-dgpu-off.service /etc/systemd/system/mbp-dgpu-off.service
	put amd-gpu-off/mbp-dgpu-resume.service /etc/systemd/system/mbp-dgpu-resume.service
	run systemctl daemon-reload; run systemctl enable mbp-dgpu-off.service mbp-dgpu-resume.service
	# the script refuses unless amdgpu is unloaded and the panel is on Intel, so starting now is safe
	run systemctl start mbp-dgpu-off.service
}

part_hibernate() {
	info "Hibernate to a dedicated swapfile, plus the Wi-Fi and SSD-cache hooks it needs."
	grep -qs '\[none\]' /sys/kernel/security/lockdown ||
		{ warn "kernel lockdown is on (Secure Boot?); hibernation is blocked. Skipping."; return; }
	[ "$(findmnt -no FSTYPE /)" = ext4 ] || { warn "root isn't ext4; this swapfile method is ext4-only. Skipping."; return; }
	command -v nvme >/dev/null || { ask "Install nvme-cli (needed by the SSD cache hook)?" && run apt-get install -y nvme-cli; }
	local sf=/swapfile-hibernate
	if [ ! -e "$sf" ]; then
		local gib=$(( ($(awk '/MemTotal/ {print $2}' /proc/meminfo) * 5 / 4 + 1048575) / 1048576 ))
		ask "Create a ${gib} GiB swapfile at $sf?" || return
		run fallocate -l "${gib}G" "$sf"; run chmod 600 "$sf"; run mkswap "$sf"; run swapon -p 10 "$sf"
	fi
	grep -qs "^$sf " /etc/fstab || { info "adding $sf to /etc/fstab"; [ -n "$DRY" ] || { cp -a /etc/fstab "/etc/fstab.bak-mbp-$STAMP"; echo "$sf none swap sw,pri=10 0 0" >> /etc/fstab; }; }
	local uuid off
	uuid=$(findmnt -no UUID -T "$sf")
	off=$(filefrag -v "$sf" 2>/dev/null | awk '$1=="0:" {sub(/\.\.$/,"",$4); print $4}')
	[ -n "$uuid" ] && [ -n "$off" ] || [ -n "$DRY" ] || { warn "couldn't read the swapfile's UUID/offset; skipping"; return; }
	info "resume device UUID=$uuid offset=$off"
	putstr /etc/default/grub.d/92-mbp-resume.cfg <<EOF
# Resume from hibernation: the swapfile /swapfile-hibernate (written by install.sh).
GRUB_CMDLINE_LINUX_DEFAULT="\$GRUB_CMDLINE_LINUX_DEFAULT resume=UUID=$uuid resume_offset=$off"
EOF
	putstr /etc/initramfs-tools/conf.d/resume <<< "RESUME=UUID=$uuid"
	put hibernate/10-mbp-hibernate.conf /etc/systemd/sleep.conf.d/10-mbp-hibernate.conf
	put hibernate/mbp-brcmfmac /usr/lib/systemd/system-sleep/mbp-brcmfmac 755
	put hibernate/mbp-nvme-cache /usr/lib/systemd/system-sleep/mbp-nvme-cache 755
	put hibernate/90-mbp-hibernate.conf /etc/UPower/UPower.conf.d/90-mbp-hibernate.conf
	run systemctl unmask sleep.target hibernate.target
	info "Real sleep (suspend) breaks 5 GHz Wi-Fi until a reboot on this Mac."
	ask "Disable suspend, so nothing can trigger it (recommended)?" && run systemctl mask suspend.target hybrid-sleep.target
	NEED_GRUB=1; NEED_INITRAMFS=1
	note "Hibernate: test it after the restart with 'sudo systemctl hibernate', then press the power button."
}

part_lid() {
	info "Closing the lid locks the screen; after 5 minutes closed, the Mac hibernates."
	st_hibernate || [ -e /usr/lib/systemd/system-sleep/mbp-brcmfmac ] || warn "hibernate isn't set up; the lid watcher needs it."
	put lid/10-mac-lid.conf /etc/systemd/logind.conf.d/10-mac-lid.conf
	put lid/mbp-lid-hibernate /usr/local/sbin/mbp-lid-hibernate 755
	put lid/mbp-lid-hibernate.service /etc/systemd/system/mbp-lid-hibernate.service
	run systemctl daemon-reload; run systemctl enable --now mbp-lid-hibernate.service
	note "Lid: the lock-on-close setting takes effect after a restart."
}

part_touchbar() {
	info "Fixes 4 bugs in the t1-touchbar driver (dark bar / dead keys after wake, oops on unload)."
	local src; src=$(ls -d /usr/src/apple-ib-drv-* 2>/dev/null | tail -1)
	if [ -z "$src" ] || [ ! -e "$src/apple-touchbar.c" ]; then
		warn "t1-touchbar isn't installed. Install it first (github.com/AJ-dev-i60/t1-touchbar), then re-run: sudo ./install.sh touchbar"
		return
	fi
	local ver=${src##*/apple-ib-drv-}
	# keep the pristine upstream file once (only if it is not already patched)
	grep -q inp_handler_registered "$src/apple-touchbar.c" || [ -e "$src/apple-touchbar.c.orig" ] ||
		run cp -a "$src/apple-touchbar.c" "$src/apple-touchbar.c.orig"
	run python3 -I touchbar/patch-apple-touchbar.py "$src/apple-touchbar.c"
	run dkms build -m apple-ib-drv -v "$ver" --force
	run dkms install -m apple-ib-drv -v "$ver" --force
	[ -e /etc/modprobe.d/apple-touchbar.conf ] || put touchbar/modprobe-apple-touchbar.conf /etc/modprobe.d/apple-touchbar.conf
	[ -e /etc/udev/rules.d/99-ibridge.rules ] || put touchbar/99-ibridge.rules /etc/udev/rules.d/99-ibridge.rules
	[ -e /etc/modules-load.d/apple-touchbar.conf ] || put touchbar/modules-load-apple-touchbar.conf /etc/modules-load.d/apple-touchbar.conf
	# usbmuxd's stock rule sets the T1's USB configuration to 0, which turns off the bar and camera
	local stock=/usr/lib/udev/rules.d/39-usbmuxd.rules
	if grep -qs '|5ac/8600/\*' "$stock" && [ ! -e /etc/udev/rules.d/39-usbmuxd.rules ]; then
		{ echo "# Copy of $stock without the Apple T1 iBridge (5ac/8600): the stock rule turns off"
		  echo "# the Touch Bar and FaceTime camera. Delete this file to restore the stock behaviour."
		  sed 's/|5ac\/8600\/\*//' "$stock"; } | putstr /etc/udev/rules.d/39-usbmuxd.rules
	fi
	warn "never unload the driver (modprobe -r apple_touchbar) unless it's the patched one."
	note "Touch Bar: the patched driver loads at the next boot."
}

part_speakers() {
	info "Speakers: davidjo/snd_hda_macbookpro (pinned commit), built against Ubuntu's kernel source,"
	info "plus a service that reloads it after every wake (the driver doesn't re-init the amps)."
	local sub; sub=$(grep -m1 'Subsystem Id' /proc/asound/card*/codec#* 2>/dev/null | awk '{print $NF}')
	[ "$sub" = 0x106b3900 ] || warn "sound codec subsystem is ${sub:-unknown}, not 0x106b3900 (the tested one)."
	warn "these speakers are fragile: test at low volume first."
	local kver srcver; kver=$(uname -r); srcver=$(echo "$kver" | sed -E 's/^([0-9]+\.[0-9]+\.[0-9]+).*/\1/')
	if [ ! -f "/usr/src/linux-source-$srcver.tar.bz2" ] || [ ! -d "/lib/modules/$kver/build" ]; then
		ask "Install linux-source-$srcver and linux-headers-$kver (needed to build it)?" &&
			run apt-get install -y "linux-source-$srcver" "linux-headers-$kver"
	fi
	run bash speakers/build-speaker-driver.sh "$kver"
	put speakers/mbp-audio-reinit /usr/local/sbin/mbp-audio-reinit 755
	put speakers/mbp-audio-resume.service /etc/systemd/system/mbp-audio-resume.service
	run systemctl daemon-reload; run systemctl enable mbp-audio-resume.service
	st_kernel-updates || note "Speakers: after every kernel update, run: sudo $HERE/speakers/build-speaker-driver.sh (or install kernel-updates, which does it for you)"
}

part_input() {
	info "Palm rejection: tags the SPI keyboard as internal so disable-while-typing works."
	put input/local-overrides.quirks /etc/libinput/local-overrides.quirks
	note "Palm rejection: takes effect at the next login."
}

part_kernel-updates() {
	info "New kernels get one trial boot and a check (Wi-Fi, screen, Touch Bar, speakers, kernel log)."
	info "Pass: it becomes the default. Fail or hang: you're back on the old kernel. You get a notification."
	local f
	for f in /etc/default/grub.d/*.cfg; do
		[ "$f" = /etc/default/grub.d/93-mbp-kernel.cfg ] && continue
		grep -qs '^GRUB_DEFAULT=' "$f" && ! grep -qs '^GRUB_DEFAULT=saved' "$f" &&
			warn "$f also sets GRUB_DEFAULT (a kernel pin?). Remove that line, or new kernels can't become the default."
	done
	if systemctl is-enabled -q mbp-audio-resume.service 2>/dev/null; then
		put speakers/build-speaker-driver.sh /usr/local/sbin/mbp-speaker-build 755
		[ -f /usr/local/share/mbp-speakers/snd_hda_macbookpro.tar.gz ] ||
			run bash speakers/build-speaker-driver.sh --fetch-only /usr/local/share/mbp-speakers/snd_hda_macbookpro.tar.gz
	fi
	put kernel-updates/mbp-kernel /usr/local/sbin/mbp-kernel 755
	put kernel-updates/mbp-kernel.sleep /usr/lib/systemd/system-sleep/mbp-kernel 755
	put kernel-updates/mbp-kernel-check.service /etc/systemd/system/mbp-kernel-check.service
	put kernel-updates/99mbp-kernel /etc/apt/apt.conf.d/99mbp-kernel
	put kernel-updates/93-mbp-kernel.cfg /etc/default/grub.d/93-mbp-kernel.cfg
	run systemctl daemon-reload; run systemctl enable mbp-kernel-check.service
	run update-grub
	run /usr/local/sbin/mbp-kernel init
	local hwe; hwe=$(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 'linux-*generic-hwe-*' 2>/dev/null | awk '/^ii/ {print $2}' | tr '\n' ' ')
	if [ -n "$hwe" ]; then
		info "Ubuntu's HWE kernels move to newer series over time (a 7.3 kernel broke Wi-Fi on this card)."
		ask "Stay on the 7.0 series by removing $hwe(linux-generic stays)?" && run apt-get remove -y $hwe
	fi
	note "Kernel updates: check any time with 'sudo mbp-kernel status'."
}

# ---------------------------------------------------------------- main
for p in "${PARTS[@]}"; do
	declare -F "part_$p" >/dev/null || { warn "unknown part '$p' (choose from: ${PARTS_ALL[*]})"; continue; }
	if "st_$p" && [ -z "$REINSTALL" ]; then say "$p"; info "already installed; skipping (use --reinstall to redo it)"; continue; fi
	say "$p"
	if [ ${#PARTS[@]} -eq ${#PARTS_ALL[@]} ] && ! ask "Install '$p'? (see $p/README.md)"; then continue; fi
	"part_$p"
done
[ -n "$NEED_INITRAMFS" ] && { say "initramfs"; run update-initramfs -u; }
[ -n "$NEED_GRUB" ] && { say "GRUB"; run update-grub; }
say "Done"
for n in "${NOTES[@]}"; do info "- $n"; done
[ -n "$DRY" ] && info "(dry run: nothing was changed)"
exit 0
