#!/bin/bash
# Rehearse logging in, without logging out: the Koda login screen (full screen; type "test" and
# press Enter; anything else shows a wrong password), then the splash (the fly-through into the
# picture), then (as it closes) the bar and the dock fly in, all for real in this session.
# Alt+F4 closes the login screen.
here=$(cd "$(dirname "$0")" && pwd)
splash="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/look-and-feel/io.github.jskrt.koda.splash"
qdbus=$(command -v qdbus6 || echo /usr/lib64/qt6/bin/qdbus)
# you, as the login screen shows you: your account, photo, and the installed theme's wallpaper
# and depth cutout (else the preview's neutral defaults)
installed=/usr/share/sddm/themes/koda
conf() { sed -n "s/^$1=//p" "$installed/theme.conf.user" 2>/dev/null | tail -1; }
real=$(getent passwd "$USER" | cut -d: -f5 | cut -d, -f1)
args=(--rehearse --name "$USER" --real-name "${real:-$USER}")
[ -f "/var/lib/AccountsService/icons/$USER" ] && args+=(--photo "/var/lib/AccountsService/icons/$USER")
[ -n "$(conf background)" ] && args+=(--background "$(conf background)")
[ -n "$(conf depthSkyline)" ] && args+=(--skyline "$(conf depthSkyline)")
[ -f "$installed/depth.png" ] && cp -f "$installed/depth.png" "$here/preview/depth.png"
QT_FORCE_STDERR_LOGGING=1 /usr/lib64/qt6/bin/qml "$here/preview/Preview.qml" -- "${args[@]}" 2>&1 |
while IFS= read -r line; do
    case "$line" in
        *KODA-LOGGED-IN*)
            # as at login: the dock shows (searchdock does this itself while the real splash is
            # up), the splash covers the login screen, and closes after about as long as Plasma
            # takes to start (~1.5 s here); the bar and the dock then fly in
            "$qdbus" io.github.jskrt.searchdock /SearchDock io.github.jskrt.searchdock.Peek 4000 >/dev/null 2>&1
            timeout 1.6 ksplashqml --test "$splash" >/dev/null 2>&1 &
            ;;
    esac
done
wait
