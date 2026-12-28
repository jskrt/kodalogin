# Koda login & lock screen

A login screen (SDDM) and lock screen (Plasma) in the same glass style as
[kodabar](https://github.com/jskrt/kodabar) and searchdock.

![Resting: a big clock in the sky, the mountains in front of it](docs/resting.png)

![Awake: you, the password field, Sleep / Restart / Shut Down](docs/awake.png)

*Shown with a stock Fedora wallpaper ("Mountain"); the peaks are cut out of the picture and drawn in
front of the resting clock.*

- **Lock** (`lockscreen/`, a Plasma shell package with only a lock screen): Plasma's own lock
  screen and authentication with Koda's clock and password field, and your fingerprint if one is
  enrolled. Unlocking zooms everything toward you and away, onto your desktop.
- **Login** (`koda/`, an SDDM theme): the same look for SDDM: a blurred wallpaper, the clock,
  your picture and name, a glass password field, other people, Sleep / Restart / Shut Down and
  the session. A wrong password is said at once (`pam/` drops Fedora's 2-second delay for the
  login screen) and the field locks for a while from the 3rd wrong try.

**Seamless login** (`koda-login-setup --seamless`, one user): a separate login screen always ends in a
moment of black, when its display server hands over to your session's. So instead, SDDM logs you
in at boot and the session starts locked: the Koda lock screen is the login screen. Unlocking
zooms it away in place onto the desktop already behind it, the bar and the dock fly in
(`arrival/`, a KWin effect), and there's no black. Your disk encryption does the protecting at
boot; use it with a wallet that has no password of its own. To avoid a blink the lock screen
tells the screen locker it's unlocked once it has zoomed away, which needs
`QML_XHR_ALLOW_FILE_WRITE=1` in KWin's environment (`koda-setup` sets it). Plasma
can't draw behind the lock, so at boot a splash (`splash/`, just your wallpaper) covers the
second it takes to draw after you unlock.

**Resting, with depth**, like an iPhone's lock screen: before you touch anything the picture is
sharp and a huge clock rests in its sky; a key or the mouse lifts the clock, blurs the picture
and shows you, and 15 seconds of nothing brings it back. `tools/koda-depth.py` cuts the land
(mountains, trees, buildings, people) out of the wallpaper so it's drawn in front of the resting
clock, and picks a light or dark clock for the sky. The clock shrinks to fit when the sky is
short or the time is wide.

- With `python3-onnxruntime` and `python3-numpy`, a neural network finds the sky (SkySeg, MIT,
  176 MB, fetched once with `koda-depth.py --get-model`). It handles snowy peaks, trees and
  people; it doesn't understand illustrations and abstract art, which then get no depth.
- Without it, a simple finder looks for a clear skyline (dark land under a lighter sky) and
  gives up when there isn't one.
- No skyline: the same resting clock, in the middle, with nothing in front.

The installers make the cutouts; the lock screen's again whenever its wallpaper changes, and each
is tied to its wallpaper so a changed picture never gets an old one.

## Install

On Fedora (44, 45, rawhide):

    sudo dnf copr enable jaskees/kodalogin
    sudo dnf install kodalogin
    koda-setup                                         # as you: lock screen, splash, arrival
    sudo koda-login-setup /path/to/wallpaper.jpg       # the Koda login screen (SDDM)
    sudo koda-login-setup --seamless /path/to/wallpaper.jpg   # …or the seamless login

From the source: `./install.sh` (as you) and `sudo ./install-login.sh [--seamless] WALLPAPER`.
The wallpaper must be readable by the login screen (e.g. under `/usr/share/wallpapers`). For the
seamless login, give your wallet (KWallet) an empty password: your disk encryption protects it.

    koda-rehearse                  # rehearse logging in, without logging out (password: test)
    koda-depth --get-model         # the sky model (176 MB), with python3-onnxruntime installed

`koda-setup --remove` and `sudo koda-login-setup --remove` undo them (the latter restores SDDM's
login rules from `/etc/pam.d/sddm.before-koda` and Plasma Login). `theme.conf` (or
`theme.conf.user` next to it) in `/usr/share/sddm/themes/koda` sets the picture, blur, dim,
24-hour clock and the restart hint. Made for Fedora 45 / Plasma 6.8; the lock screen and the
effect follow Plasma's own code closely and may need updating for later Plasma versions.

## License

GPL-3.0 (see LICENSE). The lock screen is based on Plasma's, whose files keep their
GPL-2.0-or-later / LGPL-2.0-or-later headers.
