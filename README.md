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

**Seamless login** (`install-autologin.sh`, one user): a separate login screen always ends in a
moment of black, when its display server hands over to your session's. So instead, SDDM logs you
in at boot and the session starts locked: the Koda lock screen is the login screen. Unlocking
zooms it away in place onto the desktop already behind it, the bar and the dock fly in
(`arrival/`, a KWin effect), and there's no black. Your disk encryption does the protecting at
boot; use it with a wallet that has no password of its own. To avoid a blink the lock screen
tells the screen locker it's unlocked once it has zoomed away, which needs
`QML_XHR_ALLOW_FILE_WRITE=1` in KWin's environment (`install-lockscreen.sh` sets it). Plasma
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

## Try it

    tools/koda-depth.py /path/to/wallpaper.jpg preview/depth.png   # its cutout (prints the skyline)
    qml preview/Preview.qml -- --background /path/to/wallpaper.jpg --skyline 0.52 --real-name "Your Name"
    qml preview/Preview.qml          # the login screen in a window (password: test)
    /usr/libexec/kscreenlocker_greet --testing --shell io.github.jskrt.koda   # after install-lockscreen.sh

## Install

    ./install-lockscreen.sh                          # lock screen, for you, from the next login
    sudo ./install-login.sh /path/to/wallpaper.jpg   # SDDM + the login theme, from the next boot
    ./install-splash.sh                              # the splash and the bar/dock arrival
    sudo ./install-autologin.sh                      # the seamless login (after the three above)
    ./rehearse.sh                                    # rehearse logging in, without logging out

`install-splash.sh` and `install-autologin.sh` take `--remove`; the others say at the top how
to undo them (`sudo systemctl enable --force plasmalogin.service` goes back to Plasma Login, and
`/etc/pam.d/sddm.before-koda` holds SDDM's original login rules).
`theme.conf` (or `theme.conf.user` next to it) sets the picture, blur, dim, 24-hour clock and
the restart hint. Made for Fedora 45 / Plasma 6.8; the lock screen and the effect follow Plasma's
own code closely and may need updating for later Plasma versions.

## License

GPL-3.0 (see LICENSE). The lock screen is based on Plasma's, whose files keep their
GPL-2.0-or-later / LGPL-2.0-or-later headers.
