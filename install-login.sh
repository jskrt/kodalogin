#!/bin/bash
# The Koda login screen from the source (run with sudo): installs SDDM and the Koda theme, then
# sets it up (bin/koda-login-setup). On Fedora you can install the package instead.
#     sudo ./install-login.sh [WALLPAPER]               # the Koda login screen, from the next boot
#     sudo ./install-login.sh --seamless [WALLPAPER]    # logged in at boot behind the lock screen
#                                                       #   (after ./install.sh, as you)
#     sudo ./install-login.sh --remove                  # back to SDDM's rules and Plasma Login
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)
if [ "${1:-}" != --remove ]; then
    dnf install -y sddm sddm-wayland-plasma python3-pillow
    dnf install -y python3-onnxruntime python3-numpy python3-pillow-jxl-plugin || true
    install -d /usr/share/sddm/themes/koda
    # (the theme's files, keeping the settings and cutout made for your picture)
    cp -r "$here"/koda/. /usr/share/sddm/themes/koda/
fi
exec "$here/bin/koda-login-setup" "$@"
