#!/bin/bash
# Koda from the source, for you (no sudo): copies the lock screen, the splash and the arrival
# effect into your home folder, then turns them on (bin/koda-setup). On Fedora you can install
# the package instead (see the README). The login screen is install-login.sh (sudo).
#     ./install.sh            # on (the lock screen from your next login)
#     ./install.sh --remove   # off, and the copies removed
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
data=${XDG_DATA_HOME:-$HOME/.local/share}
shell="$data/plasma/shells/io.github.jskrt.koda"
splash="$data/plasma/look-and-feel/io.github.jskrt.koda.splash"
arrival="$data/kwin/effects/kodaarrival"
if [ "${1:-}" = --remove ]; then
    "$here/bin/koda-setup" --remove
    rm -rf "${shell:?}" "${splash:?}" "${arrival:?}"
    exit
fi
mkdir -p "$(dirname "$shell")" "$(dirname "$splash")" "$(dirname "$arrival")"
rm -rf "${shell:?}" "${splash:?}" "${arrival:?}"
cp -r "$here/lockscreen" "$shell"
cp -r "$here/splash" "$splash"
cp -r "$here/arrival" "$arrival"
"$here/bin/koda-setup"
