#!/bin/bash
# Runs as root in a privileged Debian arm64 container, repository at /work, big scratch space at /b, results in /out.
#   build.sh packages            repackage Gravity's drivers into a pacman repository (/out/repo)
#   build.sh image DESKTOP       kde or gnome
set -euo pipefail
WORK=/work OUT=${OUT:-/out} B=${B:-/b} REPO_URL=${REPO_URL:-}
A=$B/arch                       # an Arch Linux ARM system to build in
VERSION=${VERSION:-$(date -u +%Y%m%d)}
KEY=68B3537F39A313B3E574D06777193F152BDBE6A6
log() { echo; echo "=== $*"; }
in_a() { chroot "$A" /usr/bin/env -i HOME=/root LANG=C.UTF-8 PATH=/usr/bin "$@"; }

arch_base() {
	[[ -e $A/.ready ]] && return
	log "Arch Linux ARM"
	apt-get -qq update; apt-get -qq install -y --no-install-recommends curl ca-certificates gnupg libarchive-tools python3 >/dev/null
	mkdir -p "$A" "$B/dl"
	for f in "" .sig; do [[ -s $B/dl/base.tar.gz$f ]] || curl -fsSL --retry 3 -o "$B/dl/base.tar.gz$f" "http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz$f"; done
	export GNUPGHOME=$B/gpg; mkdir -p -m 700 "$GNUPGHOME"
	gpg -q --batch --import $WORK/tools/archlinuxarm-build-system.asc
	gpg --batch --status-fd 1 --verify "$B/dl/base.tar.gz.sig" "$B/dl/base.tar.gz" 2>/dev/null | grep -q "VALIDSIG $KEY" || { echo "bad signature on the Arch base" >&2; exit 1; }
	bsdtar -xpf "$B/dl/base.tar.gz" -C "$A"
	mount --bind "$A" "$A"; mount -t proc proc "$A/proc"; mount --rbind /sys "$A/sys"; mount --rbind /dev "$A/dev"; mount -t tmpfs tmpfs "$A/run"
	rm -f "$A/etc/resolv.conf"; cp -L /etc/resolv.conf "$A/etc/resolv.conf"
	sed -i 's/^CheckSpace/#&/; s/^#\?DownloadUser.*/DisableSandbox/; s/^#\?ParallelDownloads.*/ParallelDownloads = 8/' "$A/etc/pacman.conf"
	grep -q '^DisableSandbox' "$A/etc/pacman.conf" || sed -i 's/^\[options\]/&\nDisableSandbox/' "$A/etc/pacman.conf"
	in_a pacman-key --init; in_a pacman-key --populate archlinuxarm
	in_a pacman -Rdd --noconfirm linux-aarch64 linux-firmware >/dev/null 2>&1 || :
	in_a pacman -Syu --noconfirm --needed base-devel arch-install-scripts btrfs-progs e2fsprogs dosfstools mtools python zip librsvg >/dev/null
	in_a id builder >/dev/null 2>&1 || in_a useradd -m builder
	touch "$A/.ready"
}

packages() {
	arch_base
	log "Packages"
	python3 -I $WORK/tools/rpms.py fetch "$A/rpm"
	rm -rf "$A/pkg"; cp -r --no-preserve=ownership $WORK/packages "$A/pkg"
	mkdir -p "$A/repo"; in_a chown -R builder /pkg /repo
	local p
	for p in gravity-arch linux-gravity gravity-platform gravity-boot mesa-gravity; do
		in_a runuser -u builder -- bash -c "cd /pkg/$p && PKGDEST=/repo PKGEXT=.pkg.tar.zst PACKAGER='gravity-arch' makepkg -df --noconfirm" >"$B/$p.log" 2>&1 || { tail -30 "$B/$p.log"; exit 1; }
		echo "$p done"
	done
	# GitHub renames ":" in file names, so no epoch may reach one.
	in_a bash -c 'cd /repo; rm -f gravity.db* gravity.files*; for f in *:*.pkg.tar.zst; do [ ! -e "$f" ] || mv "$f" "${f//:/.}"; done
		keep=(); for n in gravity-arch linux-gravity gravity-platform gravity-boot mesa-gravity; do keep+=("$(ls -t $n-[0-9]*.pkg.tar.zst | head -1)"); done
		for f in *.pkg.tar.zst; do [[ " ${keep[*]} " == *" $f "* ]] || rm "$f"; done
		repo-add -q gravity.db.tar.gz *.pkg.tar.zst; for x in db files; do rm gravity.$x; cp gravity.$x.tar.gz gravity.$x; done'
	mkdir -p "$OUT/repo"; find "$OUT/repo" -mindepth 1 -delete; cp "$A"/repo/* "$OUT/repo/"; ls -lh "$OUT/repo"
}

image() {
	local d=$1 T=$A/t/top R GV ENTRY ROOT_UUID BOOT_UUID ESP_ID KV
	[[ -s $WORK/image/desktops/$d.txt ]]; R=$T/root
	arch_base
	local G=$WORK/out/gravity   # boot.img and esp/ from Gravity's own image (tools/gravity-image.py)
	ENTRY=$(debugfs_ "ls /loader/entries" | grep -oE '[0-9a-f]{32}-[^ ]+\.conf'); ENTRY=${ENTRY%.conf}
	KV=${ENTRY#*-}
	BOOT_UUID=$(grep -oE -m1 '[0-9a-f-]{36}' $G/esp/EFI/fedora/grub.cfg)
	debugfs_ "cat \"/loader/entries/$ENTRY.conf\"" > $B/entry
	ROOT_UUID=$(grep -oE 'root=UUID=[0-9a-f-]{36}' $B/entry | cut -d= -f3)
	ESP_ID=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["volume_id"])' $G/info.json)
	local opts="idle=nop arm64.nowfxt appledrm.hdmi_audio=1 root=UUID=$ROOT_UUID rootflags=subvol=root rw selinux=0"
	grep -q 'idle=nop arm64.nowfxt appledrm.hdmi_audio=1' $B/entry || { echo "Gravity changed its kernel options; look at $B/entry" >&2; exit 1; }
	log "$d: installing (kernel $KV)"
	umount -R "$A/t/top/root" 2>/dev/null || :; rm -rf "$A/t"; mkdir -p "$R" "$T/home"
	cp "$A/etc/pacman.conf" "$A/etc/pacman-build.conf"
	python3 - "$A/etc/pacman-build.conf" <<-'P'
		import sys; f=sys.argv[1]; s=open(f).read()
		i=s.index("[core]"); open(f,"w").write(s[:i]+"[gravity]\nSigLevel = Optional TrustAll\nServer = file:///repo\n\n"+s[i:])
	P
	# shellcheck disable=SC2046
	in_a pacstrap -C /etc/pacman-build.conf -cGM /t/top/root $(cat $WORK/image/base.txt $WORK/image/desktops/$d.txt) >"$B/$d.log" 2>&1 || { tail -40 "$B/$d.log"; exit 1; }
	grep -E '^error|warning: could not' "$B/$d.log" | head || :
	[[ $(cat "$R/usr/lib/modules/gravity-current") == "$KV" ]] || { echo "kernel package is $(cat $R/usr/lib/modules/gravity-current), Gravity's boot.img has $KV" >&2; exit 1; }

	log "$d: settings"
	cat > "$R/etc/fstab" <<-F
		UUID=$ROOT_UUID / btrfs subvol=root,compress=zstd:1,x-systemd.growfs 0 0
		UUID=$ROOT_UUID /home btrfs subvol=home,compress=zstd:1 0 0
		UUID=$BOOT_UUID /boot ext4 defaults 0 2
		UUID=$(echo "${ESP_ID#0x}" | tr a-f A-F | sed 's/..../&-/') /boot/efi vfat umask=0077,nofail 0 2
	F
	mkdir -p "$R/etc/kernel" "$R/var/lib/gravity-arch" "$R/etc/sudoers.d"
	echo "$opts" > "$R/etc/kernel/cmdline"; echo "${ENTRY%%-*}" > "$R/etc/kernel/entry-token"
	echo '%wheel ALL=(ALL:ALL) ALL' > "$R/etc/sudoers.d/wheel"; chmod 440 "$R/etc/sudoers.d/wheel"
	echo arch-air > "$R/etc/hostname"; echo LANG=en_US.UTF-8 > "$R/etc/locale.conf"; echo KEYMAP=us > "$R/etc/vconsole.conf"
	sed -i 's/^#\(en_US.UTF-8\|pt_BR.UTF-8\|pt_PT.UTF-8\)/\1/' "$R/etc/locale.gen"
	[[ -z $REPO_URL ]] || python3 - "$R/etc/pacman.conf" "$REPO_URL" <<-'P'
		import sys; f,u=sys.argv[1:]; s=open(f).read(); i=s.index("[core]")
		open(f,"w").write(s[:i]+f"# Gravity's kernel, boot loader and drivers, repackaged on GitHub.\n[gravity]\nSigLevel = Optional TrustAll\nServer = {u}\n\n"+s[i:])
	P
	local dm; case $d in kde) dm=plasmalogin ;; gnome) dm=gdm ;; esac
	in_a arch-chroot /t/top/root bash -e <<-C
		locale-gen >/dev/null
		systemctl -q enable NetworkManager bluetooth systemd-resolved systemd-timesyncd gravity-setup gravity-logs gravity-zram gravity-keyring beatdropd-setup beatdropd-setup-online beatdropd $dm
		systemctl -q set-default graphical.target
		systemctl -q --global enable pipewire.socket pipewire-pulse.socket wireplumber.service beatdropd-pipewire.service
		systemctl -q mask systemd-firstboot.service
		systemd-sysusers
		install -d -m0750 -o beatdropd -g beatdropd /var/lib/beatdropd
		usermod -L root
		id alarm >/dev/null 2>&1 && userdel -r alarm || :
		gravity-kernel logs-to /var/lib/gravity-arch/arch-logs.img
		# Every driver must find its libraries here: they were built on Fedora.
		for f in /usr/lib/libvulkan_gravity.so /usr/lib/libgallium-*.so /usr/lib/libEGL_mesa.so.0 /usr/lib/libgbm.so.1 /usr/lib/dri/asahi_drv_video.so /usr/bin/beatdropd /usr/lib/lv2/triforce.lv2/triforce.so /usr/lib/liblzfse.so; do
			ldd -r \$f 2>&1 | grep -E 'not found|undefined symbol' | grep -v lv2_ && { echo "BROKEN \$f"; exit 1; } || :
		done
		python -c 'import gravity_firmware'
	C
	mv "$R/var/lib/gravity-arch/arch-logs.img" $B/arch-logs.img
	# Every computer makes its own keys: these must never be in a public image.
	rm -rf "$R/etc/pacman.d/gnupg"; rm -f "$R/var/lib/systemd/random-seed"
	if grep -rlE "BEGIN .*PRIVATE KEY" "$R/etc" "$R/root" || find "$R" -xdev -path "*private-keys-v1.d/*" | grep .; then echo "private keys in the image" >&2; exit 1; fi
	: > "$R/etc/machine-id"; find "$R/var/cache/pacman/pkg" "$R/boot" "$R/var/log" -mindepth 1 -delete; mkdir -p "$R/boot" "$R/var/log/journal"
	ln -sfn ../run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"; ln -sfn ../usr/share/zoneinfo/UTC "$R/etc/localtime"
	rm -rf "$R"/usr/share/{doc,gtk-doc}/*; rm -f "$R"/etc/ssh/ssh_host_*
	du -sm "$R" | awk '{print "installed size: " $1 " MiB"}'

	log "$d: boot files (Gravity's, plus the log saver and the name)"
	local Z=$A/t/zip; mkdir -p "$Z"; cp -r $G/esp "$Z/"; cp --sparse=always $G/boot.img "$Z/boot.img"; cp $WORK/image/arch.icns "$Z/"
	python3 $WORK/packages/gravity-boot/logo.py $WORK/packages/gravity-boot/logo.rgba "$Z/esp/m1n1/boot.bin"
	cat > $A/t/entry <<-E
		title Arch Linux ($KV)
		version $KV
		linux /vmlinuz-$KV
		initrd /arch-logs.img /initramfs-$KV.img
		options $opts
		grub_users \$grub_users
		grub_arg --unrestricted
		grub_class arch
	E
	debugfs_ "cat /grub2/grub.cfg" > $A/t/grub.cfg
	python3 - $A/t/grub.cfg <<-'P'
		import sys; f=sys.argv[1]; s=open(f).read(); a="### END /etc/grub.d/00_header ###"; assert s.count(a)==1
		open(f,"w").write(s.replace(a, a+"\n# Tell macOS's read-logs.sh that the boot got as far as GRUB.\nsearch --no-floppy --label ARCHLOGS --set=archlogs\nif [ -n \"${archlogs}\" ]; then\n  set reached=grub\n  save_env -f (${archlogs})/grub.env reached\nfi\n"))
	P
	cp $B/arch-logs.img $A/t/arch-logs.img
	in_a debugfs -w -f - /t/zip/boot.img >/dev/null 2>&1 <<-X
		rm "/loader/entries/$ENTRY.conf"
		rm /grub2/grub.cfg
		cd /grub2
		write /t/grub.cfg grub.cfg
		cd /
		write /t/arch-logs.img arch-logs.img
		cd /loader/entries
		write /t/entry "$ENTRY.conf"
	X
	in_a e2fsck -fn /t/zip/boot.img >/dev/null || { echo "boot.img is damaged" >&2; exit 1; }
	G=$A/t/zip; debugfs_img=/t/zip/boot.img
	debugfs_ "cat \"/loader/entries/$ENTRY.conf\"" | cmp - $A/t/entry; debugfs_ "cat /grub2/grub.cfg" | cmp - $A/t/grub.cfg
	unset debugfs_img

	log "$d: log partition, root filesystem"
	truncate -s 256M "$Z/logs.img"; in_a mkfs.vfat -F 32 -n ARCHLOGS /t/zip/logs.img >/dev/null
	in_a bash -c 'grub-editenv /t/grub.env create 2>/dev/null || { printf "# GRUB Environment Block\n" > /t/grub.env; head -c 1000 /dev/zero | tr "\0" "#" >> /t/grub.env; truncate -s 1024 /t/grub.env; }; mcopy -i /t/zip/logs.img /t/grub.env ::grub.env'
	touch "$Z/root.img"
	in_a mkfs.btrfs -q -U "$ROOT_UUID" -L arch --rootdir /t/top --subvol rw:root --subvol rw:home --shrink /t/zip/root.img
	truncate -s %16384 "$Z/root.img"

	log "$d: package"
	mkdir -p "$OUT/os"; rm -f "$OUT/os/arch-$d-"*.zip
	in_a bash -c 'cd /t/zip && zip -q -r -6 /t/i.zip esp boot.img logs.img root.img arch.icns'
	cp "$A/t/i.zip" "$OUT/os/arch-$d-$VERSION.zip"
	python3 - "$OUT/os/arch-$d.json" "$d" "$VERSION" "$ESP_ID" "$Z/root.img" <<-'P'
		import json, os, sys
		f, d, v, esp, root = sys.argv[1:]
		n = {"kde": "KDE Plasma", "gnome": "GNOME"}[d]
		L = lambda name, size, image, **k: {"name": name, "type": "Linux", "size": f"{size}B", "image": image, **k}
		json.dump({"name": f"Arch Linux {n} ({v})", "default_os_name": "Arch Linux", "boot_object": "m1n1.bin", "next_object": "m1n1/boot.bin",
		  "package": f"arch-{d}-{v}.zip", "icon": "arch.icns", "supported_fw": ["26.6.2"], "supported_boards": ["j713"], "extras": [],
		  "partitions": [{"name": "EFI", "type": "EFI", "size": "524288000B", "format": "fat", "volume_id": esp, "copy_firmware": True, "copy_installer_data": True, "source": "esp"},
		    L("Boot", 1 << 30, "boot.img"), L("Logs", 256 << 20, "logs.img"), L("Root", os.path.getsize(root), "root.img", expand=True)]}, open(f, "w"), indent=1)
	P
	rm -rf "$A/t"; fstrim / 2>/dev/null || :; ls -lh "$OUT/os"
}
debugfs_() { in_a debugfs -R "$1" "${debugfs_img:-/gravity-boot.img}" 2>/dev/null; }

case ${1:-} in
	packages) packages ;;
	image) arch_base; cp --sparse=always $WORK/out/gravity/boot.img "$A/gravity-boot.img"; image "$2" ;;
	*) echo "usage: build.sh packages | image kde|gnome" >&2; exit 1 ;;
esac
