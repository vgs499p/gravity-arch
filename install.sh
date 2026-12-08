#!/bin/sh
# In macOS: open Gravity's own installer with the Arch images. It asks before it changes the disk.
#   curl -fsSL https://raw.githubusercontent.com/vgs499p/gravity-arch/main/install.sh | sh
if true; then   # so nothing runs if only half of this arrives
	set -eu
	repo=vgs499p/gravity-arch
	[ "$(uname -s)" = Darwin ] || { echo "Run this in macOS." >&2; exit 1; }
	[ "$(sysctl -n hw.model)" = Mac16,12 ] || { echo "Gravity Arch is only for the 13-inch MacBook Air M4." >&2; exit 1; }
	export INSTALLER_DATA="https://github.com/$repo/releases/latest/download/installer_data.json"
	export REPO_BASE="https://raw.githubusercontent.com/$repo/main"   # for boot/m1n1.bin, the first stage with Arch's logo
	for u in "$INSTALLER_DATA" "$REPO_BASE/boot/m1n1.bin.sha256"; do curl -fsSL -o /dev/null "$u" || { echo "Cannot reach $u" >&2; exit 1; }; done
	script=$(curl -fsSL https://install.gravitylinux.org)
	sh -c "$script" gravity-install --update
	exec caffeinate -dis "/Applications/Gravity Installer.app/Contents/Resources/launch.sh" --catalog "$INSTALLER_DATA" --repository "$REPO_BASE" "$@"
fi
