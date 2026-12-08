#!/bin/bash
# In macOS: copy Arch's boot logs to your home folder and say how far the last start got. Changes nothing on the Linux side.
set -u
[ "$(uname -s)" = Darwin ] || { echo "Run this in macOS."; exit 1; }
[ "$(id -u)" = 0 ] || exec sudo bash "$0" "$@"
home=$(eval echo "~${SUDO_USER:-root}"); dest="$home/arch-logs-$(date +%Y%m%d-%H%M%S)"; tmp=$(mktemp -d); found=
uboot() { # U-Boot leaves ubootefi.var on the EFI partition
	local e m; for e in $(diskutil list disk0 | awk '/ EFI /{print $NF}'); do
		diskutil quiet mount readOnly "$e" || continue
		m=$(diskutil info -plist "$e" | plutil -extract MountPoint raw -o - -)
		[ ! -e "$m/ubootefi.var" ] || ls -lT "$m/ubootefi.var"; diskutil quiet unmount "$e"
	done; }
for p in $(diskutil list disk0 | awk '/Linux Filesystem/{print $NF}'); do
	[ "$(diskutil info -plist "$p" | plutil -extract Size raw -o - -)" = 268435456 ] || continue
	# macOS won't mount a Linux-type partition, so copy it (256 MB) and open the copy.
	dd if="/dev/r$p" of="$tmp/logs.img" bs=1m 2>/dev/null || continue
	m=$(hdiutil attach -readonly -nobrowse -imagekey diskimage-class=CRawDiskImage "$tmp/logs.img" 2>/dev/null | grep -o '/Volumes/.*') || continue
	if [ -e "$m/grub.env" ]; then found=1; mkdir -p "$dest"; cp "$m"/*.txt "$m"/grub.env "$dest/" 2>/dev/null; fi
	hdiutil detach -quiet "$m"; [ -z "$found" ] || break
done
rm -rf "$tmp"
[ -n "$found" ] || { echo "No Arch log partition found."; exit 1; }
u=$(uboot); grub=$(grep -a '^reached=grub' "$dest/grub.env")
{ echo "U-Boot saved settings: ${u:-never}"; echo "GRUB: ${grub:-never reached}"; echo "Linux: $(cat "$dest/stage.txt" 2>/dev/null || echo never started)"; } | tee "$dest/summary.txt"
echo
if [ -s "$dest/stage.txt" ]; then echo "The newest boot-*.txt files show what Linux was doing."
elif [ -n "$grub" ]; then echo "It stopped after GRUB, before Linux could write anything: photograph the screen."
else echo "It stopped before GRUB (m1n1 or U-Boot). White Arch logo: first stage. Blue: second stage or U-Boot."
	echo "To see m1n1's text on the next start, see \"Stuck at the logo\" in the README."; fi
[ -z "${SUDO_USER:-}" ] || chown -R "$SUDO_USER" "$dest"
echo "Saved in $dest"
