// SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
// SPDX-License-Identifier: GPL-3.0-or-later
// Try the theme in a window, without SDDM: stand-ins for what SDDM gives a theme.
//   qml preview/Preview.qml
// The password "test" logs in; anything else is wrong.
import QtQuick
import QtQuick.Window

Window {
    // (koda-rehearse: qml Preview.qml -- --rehearse : full screen, and quits once logged in)
    readonly property bool rehearse: Qt.application.arguments.indexOf("--rehearse") >= 0
    // (who and what it shows: neutral by default; koda-rehearse passes yours, e.g.
    //  -- --name you --real-name "Your Name" --photo /var/lib/AccountsService/icons/you
    //     --background /path/to/wallpaper.jpg --skyline 0.52 --depth cutout.png
    //     --theme /usr/share/sddm/themes/koda/Main.qml)
    function arg(name, fallback) {
        const a = Qt.application.arguments, i = a.indexOf("--" + name)
        return i >= 0 && i + 1 < a.length ? a[i + 1] : fallback
    }
    visibility: rehearse ? Window.FullScreen : Window.Windowed
    // (stays up a moment after logging in, so koda-rehearse can open the splash over it, as the real
    // splash follows the login screen without your desktop in between)
    Timer { id: quitAfter; interval: 900; onTriggered: Qt.quit() }
    width: 1440
    height: 900
    visible: true
    title: "Koda login screen — preview"
    color: "black"

    QtObject {
        id: sddm
        property bool canSuspend: true
        property bool canReboot: true
        property bool canPowerOff: true
        signal loginFailed()
        signal loginSucceeded()
        function login(user, password, session) {
            console.log("login", user, "session", session)
            failTimer.ok = password === "test"
            // (about as long as the real check takes: ~0.1 s either way, with Koda's login rules)
            failTimer.interval = 150
            failTimer.restart()
        }
        function suspend() { console.log("suspend") }
        function reboot() { console.log("reboot") }
        function powerOff() { console.log("power off") }
    }
    Timer { id: failTimer; interval: 900; property bool ok: false; onTriggered: { if (ok) { sddm.loginSucceeded(); if (rehearse) { console.info("KODA-LOGGED-IN"); quitAfter.start() } } else sddm.loginFailed() } }

    ListModel {
        id: userModel
        property int lastIndex: 0
        Component.onCompleted: append({ name: arg("name", "user"), realName: arg("real-name", "Your Name"), icon: arg("photo", "") })
    }
    ListModel {
        id: sessionModel
        property int lastIndex: 0
        ListElement { name: "Plasma (Wayland)" }
        ListElement { name: "Plasma (X11)" }
    }
    QtObject {
        id: keyboard
        property bool capsLock: false
    }
    QtObject {
        id: config
        property string background: arg("background", "/usr/share/wallpapers/Fedora/contents/images/3840x2160.jxl")
        property real blur: 0.85
        property real dim: 0.3
        property bool use24h: false
        // made by: tools/koda-depth.py <the background> preview/depth.png (koda-rehearse does it)
        property string depth: arg("depth", Qt.resolvedUrl("depth.png"))
        property real depthSkyline: Number(arg("skyline", "0"))
        property string ink: "light"
        property string depthFor: Qt.md5(background)
    }

    Loader {
        anchors.fill: parent
        source: arg("theme", Qt.resolvedUrl("../koda/Main.qml"))
    }
}
