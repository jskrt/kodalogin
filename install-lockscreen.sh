#!/bin/bash
# Koda lock screen (no sudo): installs it for you and tells KWin, which starts the screen
# locker, to use it. Takes effect at your next login. To go back:
#     systemctl --user disable --now koda-depth.path
#     rm -r ~/.local/share/plasma/shells/io.github.jskrt.koda ~/.config/systemd/user/plasma-kwin_wayland.service.d/koda-lockscreen.conf \
#           ~/.config/systemd/user/koda-depth.{path,service} ~/.local/bin/koda-depth ~/.local/share/koda
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
dest=~/.local/share/plasma/shells/io.github.jskrt.koda
rm -rf "$dest"; mkdir -p "$(dirname "$dest")"; cp -r "$here/lockscreen" "$dest"
d=~/.config/systemd/user/plasma-kwin_wayland.service.d; mkdir -p "$d"
cat > "$d/koda-lockscreen.conf" <<'CONF'
# Koda lock screen: KWin starts the screen locker, which picks its theme from
# PLASMA_DEFAULT_SHELL. Set only for KWin so plasmashell (and its desktop layout) is untouched.
[Service]
Environment=PLASMA_DEFAULT_SHELL=io.github.jskrt.koda
# lets the lock screen tell the screen locker "Unlocked" as soon as you're in, so it zooms away over
# the desktop (no black between it closing and the unlock); QML in KWin may write files via XHR
Environment=QML_XHR_ALLOW_FILE_WRITE=1
CONF
# depth, like an iPhone: the lock screen wallpaper's mountains in front of the clock, made now
# and again whenever the lock screen's wallpaper changes
mkdir -p ~/.local/bin ~/.config/systemd/user
install -m755 "$here/tools/koda-depth.py" ~/.local/bin/koda-depth
cat > ~/.config/systemd/user/koda-depth.service <<'UNIT'
[Unit]
Description=Koda lock screen: cut out the wallpaper's mountains for the depth effect
[Service]
Type=oneshot
ExecStart=%h/.local/bin/koda-depth --lock
UNIT
cat > ~/.config/systemd/user/koda-depth.path <<'UNIT'
[Unit]
Description=Koda lock screen: watch for a new lock screen wallpaper
[Path]
PathChanged=%h/.config/kscreenlockerrc
[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload
systemctl --user enable --now koda-depth.path
# the sky model (176 MB), for depth on more pictures; without it (or without python3-onnxruntime
# and python3-numpy) a simpler skyline finder is used
[ -f "${XDG_DATA_HOME:-$HOME/.local/share}/koda/models/skyseg.onnx" ] || ~/.local/bin/koda-depth --get-model || true
python3 -c 'import onnxruntime, numpy' 2>/dev/null || echo "For the sky model: sudo dnf install python3-onnxruntime python3-numpy python3-pillow-jxl-plugin"
~/.local/bin/koda-depth --lock || true
echo "Done: the Koda lock screen is used from your next login."
