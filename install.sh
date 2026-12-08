#!/bin/bash
# In macOS: open Gravity's own installer with the Arch images in out/. It asks before it changes the disk.
set -euo pipefail
cd "$(dirname "$0")"
[ "$(uname -s)" = Darwin ] || { echo "Run this in macOS." >&2; exit 1; }
[ "$(sysctl -n hw.model)" = Mac16,12 ] || { echo "These images are for the 13-inch MacBook Air M4." >&2; exit 1; }
[ -s out/installer_data.json ] && [ -s out/boot/m1n1.bin ] || { echo "Build the images first (see README)." >&2; exit 1; }
app="/Applications/Gravity Installer.app/Contents/Resources/launch.sh"
[ -x "$app" ] || { echo "Install Gravity's installer first: curl -fsSL https://install.gravitylinux.org | sh" >&2; exit 1; }
# The installer runs partly as root and refuses odd paths, so give it a plain one.
pub=/Users/Shared/gravity-arch; mkdir -p "$pub/os" "$pub/boot"
(cd out && for f in boot/m1n1.bin boot/m1n1.bin.sha256 installer_data.json os/*.zip; do cp -c "$f" "$pub/$f"; done)
exec caffeinate -dis "$app" --catalog "file://$pub/installer_data.json" --repository "file://$pub" "$@"
