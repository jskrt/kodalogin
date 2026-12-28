#!/bin/bash
# Koda seamless login (single user): SDDM logs you in at boot without showing a login screen,
# and your session starts locked: the Koda lock screen is your login screen. Unlocking (password
# or fingerprint) zooms it away in place onto the desktop already loaded behind it: no black,
# no reload. Your disk password at boot does the protecting.
#
#     sudo ./install-autologin.sh            # for the person running sudo
#     sudo ./install-autologin.sh --remove   # back to logging in at the Koda login screen
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
user=${SUDO_USER:?run with sudo from your own account}
home=$(getent passwd "$user" | cut -d: -f6)
as_user() { sudo -u "$user" env HOME="$home" "$@"; }

if [ "${1:-}" = --remove ]; then
    rm -f /etc/sddm.conf.d/koda-autologin.conf
    as_user kwriteconfig6 --file kscreenlockerrc --group Daemon --key LockOnStart --delete
    as_user kwriteconfig6 --file ksplashrc --group KSplash --key Engine KSplashQML
    as_user kwriteconfig6 --file ksplashrc --group KSplash --key Theme io.github.jskrt.koda.splash
    echo "Removed: you log in at the Koda login screen again from the next boot."
    exit
fi

install -d /etc/sddm.conf.d
cat > /etc/sddm.conf.d/koda-autologin.conf <<CONF
# Koda seamless login: log $user in at boot; the session starts locked (kscreenlockerrc LockOnStart)
[Autologin]
User=$user
Session=plasma.desktop
Relogin=false
CONF
# start locked; under the lock screen, the Koda splash (just your wallpaper) covers Plasma
# loading, so unlocking early shows the same wallpaper until the desktop is ready (with no splash
# that was black, and the bar and dock weren't there yet to fly in)
as_user kwriteconfig6 --file kscreenlockerrc --group Daemon --key LockOnStart true
as_user kwriteconfig6 --file ksplashrc --group KSplash --key Engine KSplashQML
as_user kwriteconfig6 --file ksplashrc --group KSplash --key Theme io.github.jskrt.koda.splash
echo "Done: from the next boot you're logged in automatically, behind the Koda lock screen."
