Name:           kodalogin
Version:        0.1
Release:        1%{?dist}
Summary:        Glass lock screen, login screen and seamless login for KDE Plasma
License:        GPL-3.0-or-later AND GPL-2.0-or-later AND LGPL-2.0-or-later
URL:            https://github.com/jskrt/kodalogin
Source0:        %{url}/archive/v%{version}/%{name}-%{version}.tar.gz
BuildArch:      noarch

# The lock screen is Plasma 6.8's own, restyled; the login screen is an SDDM theme
Requires:       kscreenlocker >= 6.8
Requires:       kwin >= 6.8
Requires:       plasma-workspace >= 6.8
Requires:       sddm
Requires:       sddm-wayland-plasma
Requires:       qt6qml(QtCore)
Requires:       qt6qml(QtQuick.Effects)
Requires:       qt6qml(Qt5Compat.GraphicalEffects)
Requires:       qt6qml(Qt.labs.folderlistmodel)
Requires:       qt6qml(org.kde.kirigami)
Requires:       qt6qml(org.kde.kcmutils)
Requires:       qt6qml(org.kde.ksvg)
Requires:       qt6qml(org.kde.plasma.components)
Requires:       qt6qml(org.kde.plasma.extras)
Requires:       qt6qml(org.kde.breeze.components)
Requires:       qt6qml(org.kde.kscreenlocker)
# koda-depth (the depth cutout), the splash's wallpaper copy, the setup commands
Requires:       python3
Requires:       python3-pillow
Requires:       kf6-kconfig
Requires:       systemd
# the sky model (a neural network, fetched with koda-depth --get-model) for depth on more
# pictures; Fedora's own .jxl wallpapers
Recommends:     python3-onnxruntime
Recommends:     python3-numpy
Recommends:     python3-pillow-jxl-plugin
Suggests:       ImageMagick

%description
Koda is a lock screen and login screen for KDE Plasma in one pane of glass:
before you touch anything a huge clock rests in the sky of your wallpaper,
with
the mountains (cut out of the picture) in front of it; a key brings up your
picture and a glass password field, and unlocking zooms everything toward
you and away, onto your desktop, as the bar and the dock fly in.

The seamless login logs you in at boot behind the lock screen, so the lock
screen is your login screen and there's no black between it and the
desktop. The SDDM login screen says a wrong password at once and locks the
field for a while after three wrong tries.

After installing: run koda-setup as yourself for the lock screen, splash and
arrival; then, as root, koda-login-setup [--seamless] /path/to/wallpaper for
the login screen. koda-rehearse rehearses logging in without logging out.

%prep
%autosetup

%build
# nothing to build

%install
install -d %{buildroot}%{_datadir}/sddm/themes %{buildroot}%{_datadir}/plasma/shells \
    %{buildroot}%{_datadir}/plasma/look-and-feel %{buildroot}%{_datadir}/kwin/effects
cp -r koda %{buildroot}%{_datadir}/sddm/themes/koda
cp -r lockscreen %{buildroot}%{_datadir}/plasma/shells/io.github.jskrt.koda
cp -r splash %{buildroot}%{_datadir}/plasma/look-and-feel/io.github.jskrt.koda.splash
cp -r arrival %{buildroot}%{_datadir}/kwin/effects/kodaarrival
install -Dm644 -t %{buildroot}%{_datadir}/koda/pam pam/sddm pam/koda-password-auth
install -Dm644 preview/Preview.qml %{buildroot}%{_datadir}/koda/preview/Preview.qml
install -Dm755 tools/koda-depth.py %{buildroot}%{_bindir}/koda-depth
install -Dm755 -t %{buildroot}%{_bindir} bin/koda-setup bin/koda-login-setup bin/koda-rehearse
install -Dm755 libexec/koda-splash-wallpaper %{buildroot}%{_libexecdir}/koda/koda-splash-wallpaper
install -Dm644 xdg/plasma-workspace/env/koda-lock-on-start.sh %{buildroot}%{_sysconfdir}/xdg/plasma-workspace/env/koda-lock-on-start.sh

%files
%license LICENSE
%doc README.md
%{_bindir}/koda-depth
%{_bindir}/koda-setup
%{_bindir}/koda-login-setup
%{_bindir}/koda-rehearse
%{_libexecdir}/koda/
%config(noreplace) %{_sysconfdir}/xdg/plasma-workspace/env/koda-lock-on-start.sh
%{_datadir}/koda/
%{_datadir}/sddm/themes/koda/
%{_datadir}/plasma/shells/io.github.jskrt.koda/
%{_datadir}/plasma/look-and-feel/io.github.jskrt.koda.splash/
%{_datadir}/kwin/effects/kodaarrival/

%changelog
* Sun Dec 27 2026 Jaskeerat Sethi <9060866+jskrt@users.noreply.github.com> - 0.1-1
- First release
