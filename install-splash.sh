#!/bin/bash
# Koda splash and arrival (no sudo), the end of the login fly-through: your wallpaper lands
# (zooms back into place) while Plasma starts, instead of the Plasma logo, and as it closes the
# bar and the dock fly in to their places. To go back:  ./install-splash.sh --remove
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
data=${XDG_DATA_HOME:-$HOME/.local/share}
dest="${data:?}/plasma/look-and-feel/io.github.jskrt.koda.splash"
if [ "${1:-}" = --remove ]; then
    systemctl --user disable --now koda-splash.path 2>/dev/null || true
    rm -rf "${dest:?}" ~/.config/systemd/user/koda-splash.{path,service} ~/.local/bin/koda-splash-wallpaper
    kwriteconfig6 --file ksplashrc --group KSplash --key Theme --delete
    kwriteconfig6 --file ksplashrc --group KSplash --key Engine --delete
    kwriteconfig6 --file kwinrc --group Plugins --key kodaarrivalEnabled false
    /usr/lib64/qt6/bin/qdbus org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect kodaarrival >/dev/null 2>&1 || true
    rm -rf "${data:?}/kwin/effects/kodaarrival"
    echo "Removed; Plasma's splash is back."; exit
fi
rm -rf "${dest:?}"; mkdir -p "$(dirname "$dest")"; cp -r "$here/splash" "$dest"
# keeps contents/splash/wallpaper linked to the desktop's wallpaper
mkdir -p ~/.local/bin ~/.config/systemd/user
cat > ~/.local/bin/koda-splash-wallpaper <<'SH'
#!/bin/bash
# links the Koda splash's `wallpaper` to the desktop's wallpaper (from Plasma's desktop layout)
dest="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/look-and-feel/io.github.jskrt.koda.splash/contents/splash/wallpaper"
url=$(grep -A4 '^\[Containments\]\[[0-9]*\]\[Wallpaper\]\[org.kde.image\]\[General\]' ~/.config/plasma-org.kde.plasma.desktop-appletsrc 2>/dev/null | sed -n 's/^Image=//p' | head -1)
path=$(python3 -c 'import sys, urllib.parse as u; s=sys.argv[1]; print(u.unquote(u.urlparse(s).path) if s.startswith("file:") else s)' "$url")
# a screen-sized copy (the splash may be on screen for only a second or two: a full-size photo
# wouldn't decode in time)
[ -f "$path" ] && python3 -c '
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
w = 3840
if im.width > w: im = im.resize((w, round(im.height * w / im.width)), Image.LANCZOS)
im.save(sys.argv[2] + ".new.jpg", quality=90)
avg = im.resize((1, 1), Image.BOX).getpixel((0, 0))
open(sys.argv[3], "w").write("// the wallpaper'"'"'s average colour (rewritten with the wallpaper)\nvar value = \"#%02x%02x%02x\";\n" % avg)' "$path" "$dest" "$(dirname "$dest")/colour.js" && mv -f "$dest.new.jpg" "$dest.jpg" && rm -f "$dest"
SH
chmod +x ~/.local/bin/koda-splash-wallpaper
cat > ~/.config/systemd/user/koda-splash.service <<'UNIT'
[Unit]
Description=Koda splash: link the desktop wallpaper
[Service]
Type=oneshot
ExecStart=%h/.local/bin/koda-splash-wallpaper
UNIT
cat > ~/.config/systemd/user/koda-splash.path <<'UNIT'
[Unit]
Description=Koda splash: watch for a new desktop wallpaper
[Path]
PathChanged=%h/.config/plasma-org.kde.plasma.desktop-appletsrc
[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload
systemctl --user enable --now koda-splash.path
~/.local/bin/koda-splash-wallpaper
kwriteconfig6 --file ksplashrc --group KSplash --key Engine KSplashQML
kwriteconfig6 --file ksplashrc --group KSplash --key Theme io.github.jskrt.koda.splash
# the arrival: the bar and the dock fly in as the splash closes
rm -rf "${data:?}/kwin/effects/kodaarrival"; mkdir -p "$data/kwin/effects"
cp -r "$here/arrival" "$data/kwin/effects/kodaarrival"
kwriteconfig6 --file kwinrc --group Plugins --key kodaarrivalEnabled true
qdbus=$(command -v qdbus6 || echo /usr/lib64/qt6/bin/qdbus)
"$qdbus" org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect kodaarrival >/dev/null 2>&1 || true
"$qdbus" org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect kodaarrival >/dev/null 2>&1 || true
echo "Done: the Koda splash and arrival are used from your next login."
