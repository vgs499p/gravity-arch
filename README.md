# Gravity Arch

Arch Linux ARM for the 13-inch MacBook Air M4, with KDE Plasma or GNOME.

It starts with [Gravity Linux](https://gravitylinux.org)'s own boot files. Only the logo, the menu entry and the system behind them are different. Gravity's kernel and drivers are repackaged as built. This project isn't made by Gravity Linux or Arch Linux.

## Install (in macOS)

    curl -fsSL https://raw.githubusercontent.com/vgs499p/gravity-arch/main/install.sh | sh

This opens Gravity's installer with the Arch images. Back up first: it makes macOS's part of the disk smaller. Choose a desktop, follow its instructions, and answer a few questions in text the first time Arch starts.

## Update (in Arch)

    sudo pacman -Syu

That includes Gravity's kernel, boot loader and drivers: a GitHub workflow repackages new ones daily. The previous kernel stays in the boot menu.

## If it doesn't start

In macOS:

    curl -fsSLO https://raw.githubusercontent.com/vgs499p/gravity-arch/main/read-logs.sh && bash read-logs.sh

Linux saves its log to a small partition from the moment it can reach the disk. This copies the log to your home folder and says how far the start got. m1n1 and U-Boot can't write logs, so for those go by the picture: a white Arch logo is the first stage, a blue one the second.

### Stuck at the logo

m1n1 prints what it's doing if macOS's verbose flag is set. In macOS, then start Arch and photograph the screen:

    sudo nvram boot-args="-v $(nvram boot-args 2>/dev/null | cut -f2-)"

To undo it, run `sudo nvram boot-args="..."` with what it was before.

## Build

`tools/gravity-image.py out` fetches the boot files from Gravity's current image. If the build then says the kernels differ, run `tools/rpms.py update` with that image's kernel number (like 538), and build again. Then, in a privileged arm64 Debian container with this folder at `/work` and `out/` at `/out`, run `image/build.sh packages` and `image/build.sh image kde` (or `gnome`), and finally `tools/catalog.py out URL`, where URL is where the images will be.

A desktop is a list of packages in `image/desktops/`.
