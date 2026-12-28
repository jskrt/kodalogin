#!/bin/bash
# Koda login screen: installs SDDM and the Koda theme, and makes SDDM the login screen.
# Run with sudo. Plasma Login Manager stays installed; to go back:
#     sudo systemctl enable --force plasmalogin.service   (then reboot)
# (and the login rules: sudo mv /etc/pam.d/sddm.before-koda /etc/pam.d/sddm)
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)

dnf install -y sddm sddm-wayland-plasma python3-onnxruntime python3-numpy python3-pillow-jxl-plugin

# the theme
rm -rf /usr/share/sddm/themes/koda
install -d /usr/share/sddm/themes/koda
cp -r "$here"/koda/. /usr/share/sddm/themes/koda/
# your picture, if given (it must be a file the login screen can read, e.g. under /usr/share/wallpapers)
if [ -n "${1:-}" ]; then
    printf '[General]\nbackground=%s\n' "$1" > /usr/share/sddm/themes/koda/theme.conf.user
    # Resting clock and depth, like an iPhone: the picture's land in front of the clock (if it
    # has a skyline), and a light or dark clock for its sky. Uses the sky model if it's there.
    out=$("$here/tools/koda-depth.py" "$1" /usr/share/sddm/themes/koda/depth.png)
    echo "$out"
    sky=$(sed -n 's/^skyline=//p' <<<"$out"); ink=$(sed -n 's/^ink=//p' <<<"$out")
    {
        printf 'ink=%s\ndepthFor=%s\n' "${ink:-light}" "$(printf '%s' "$1" | md5sum | cut -d' ' -f1)"
        if [ -n "$sky" ] && [ "$sky" != none ]; then
            printf 'depth=/usr/share/sddm/themes/koda/depth.png\ndepthSkyline=%s\n' "$sky"
        fi
    } >> /usr/share/sddm/themes/koda/theme.conf.user
fi
restorecon -R /usr/share/sddm/themes/koda 2>/dev/null || true

# a wrong password is reported at once (no 2-second delay; the theme locks the field after 3
# wrong tries instead); the original is kept as /etc/pam.d/sddm.before-koda
[ -e /etc/pam.d/sddm.before-koda ] || cp -p /etc/pam.d/sddm /etc/pam.d/sddm.before-koda
install -m 644 "$here/pam/koda-password-auth" /etc/pam.d/koda-password-auth
install -m 644 "$here/pam/sddm" /etc/pam.d/sddm
restorecon /etc/pam.d/sddm /etc/pam.d/koda-password-auth 2>/dev/null || true

# use it
install -d /etc/sddm.conf.d
printf '[Theme]\nCurrent=koda\n' > /etc/sddm.conf.d/koda.conf

# SDDM instead of Plasma Login Manager, from the next boot
systemctl enable --force sddm.service
echo "Done: the Koda login screen appears after a reboot."
