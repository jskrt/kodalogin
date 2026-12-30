// SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
// SPDX-License-Identifier: GPL-3.0-or-later
// Koda: an SDDM login screen in one pane of glass, to match kodabar and searchdock.
//
//   the wallpaper, softly blurred and dimmed, with a large clock
//   your photo and name, and a glass password field (Enter to log in)
//   other people on the computer, if there are several
//   Sleep / Restart / Shut Down, and the session (Plasma on Wayland or X11)
//
// SDDM provides: sddm (login, power), userModel, sessionModel, keyboard, config (theme.conf)
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtCore
import org.kde.kirigami as Kirigami

Rectangle {
    id: root
    width: 1440
    height: 900
    color: "black"

    readonly property color ink: "white"
    readonly property color glass: Qt.rgba(1, 1, 1, 0.14)
    readonly property color glassHover: Qt.rgba(1, 1, 1, 0.22)
    readonly property color edge: Qt.rgba(1, 1, 1, 0.22)
    readonly property string fontFamily: Kirigami.Theme.defaultFont.family

    property int userIndex: userModel.lastIndex >= 0 ? userModel.lastIndex : 0
    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
    property bool busy: false
    // Logging in: everything on the screen (the clock, you, the buttons) zooms toward you and
    // fades, and the blur and dimming clear, leaving the plain wallpaper, the same as the
    // desktop's. SDDM closes this screen a moment after the password is accepted, so the Koda
    // splash shows this same screen and plays it there (flyAway()); the bar and dock then fade in.
    property real away: 0
    readonly property real awayScale: 1 + away * 0.45
    function flyAway() { awayAnim.restart() }
    NumberAnimation { id: awayAnim; target: root; property: "away"; to: 1; duration: 700; easing.type: Easing.Bezier; easing.bezierCurve: [0.65, 0, 0.35, 1, 1, 1]   /* Koda motion: between whole-screen states */ }
    // (scales an item around the middle of the screen, so they all move outward together)
    component AwayZoom: Scale {
        required property Item item
        origin.x: root.width / 2 - item.x
        origin.y: root.height / 2 - item.y
        xScale: root.awayScale
        yScale: root.awayScale
    }
    property bool failed: false

    // Wrong passwords: said at once (no delay in the login rules); from the 3rd wrong try on, the
    // field locks for a while (30 s, 1 min, 5 min, then 15 min), and the count survives the login
    // screen restarting. A right password resets it.
    Settings {
        id: lockout
        category: "KodaLockout"
        property int failures: 0
        property double until: 0      // (ms since 1970)
    }
    property double now: Date.now()
    Timer { interval: 1000; repeat: true; running: root.lockedOut; onTriggered: root.now = Date.now() }
    readonly property bool lockedOut: lockout.until > now
    readonly property string lockoutLeft: {
        const left = Math.max(0, Math.ceil((lockout.until - now) / 1000))
        return Math.floor(left / 60) + ":" + String(left % 60).padStart(2, "0")
    }
    function noteFailure() {
        lockout.failures += 1
        const waits = [30, 60, 300, 900]     // seconds, from the 3rd wrong try
        if (lockout.failures >= 3) {
            now = Date.now()
            lockout.until = now + 1000 * waits[Math.min(lockout.failures - 3, waits.length - 1)]
        }
        lockout.sync()
    }

    // Resting (like an iPhone's lock screen): until you press a key or move the mouse the picture
    // is sharp and a huge clock rests in the sky; then it blurs, the clock rises and you appear.
    // Depth: config.depth is the wallpaper's land cut out by tools/koda-depth.py, drawn in front
    // of the resting clock so the mountains hide part of it; depthSkyline is where the land
    // starts and ink the clock's colour on that sky. They count only if made for this picture
    // (depthFor = md5 of background), so a changed wallpaper never gets an old cutout.
    readonly property bool depthValid: config.depthFor !== undefined && String(config.depthFor) === Qt.md5(String(config.background))
    readonly property string depthFile: depthValid && config.depth ? (String(config.depth).startsWith("/") ? "file://" + config.depth : String(config.depth)) : ""
    // (counted on while it loads, so the first frame already rests; off if it can't be read)
    readonly property bool depthOn: depthFile !== "" && foreground.status !== Image.Error
    // where the clock rests: on the skyline, or (no depth) the middle of the screen
    readonly property real skyline: depthOn && Number(config.depthSkyline) > 0 ? Number(config.depthSkyline) : 0.56
    // light (white) or dark clock while resting, on a picture's sky
    readonly property bool darkInk: depthValid && String(config.ink) === "dark"
    // Several screens: only one asks for the password, as on a Mac: the laptop's own screen if it's
    // on, else the primary one. The others stay the resting clock. (SDDM draws each screen
    // separately, so each works it out for itself; "primaryScreen" is SDDM's.)
    function isBuiltIn(name) { return /^(eDP|LVDS|DSI)/.test(name) }
    readonly property bool hasBuiltIn: Qt.application.screens.some(s => isBuiltIn(s.name))
    readonly property bool loginHere: Qt.application.screens.length < 2
        || (hasBuiltIn ? isBuiltIn(Screen.name) : (typeof primaryScreen === "undefined" || primaryScreen))
    property bool woken: false
    readonly property bool awake: woken || busy
    readonly property int moveTime: 600
    // Waking happens in two steps so the clock never shows in front of the mountains: first it
    // rises out from behind them (everything still sharp), then the cutout goes (unseen: it is
    // the same picture, undimmed) and the blur, dim and you come in. Resting is the reverse.
    property real rest: 0       // the clock: 1 resting among the mountains … 0 at the top
    property real soft: 1       // blur, dim and you: 0 … 1
    property bool cutout: false // the mountains drawn in front of the clock
    // (no animation while the pictures load: it opens straight into resting)
    property bool started: false
    Timer { running: root.depthFile === "" || foreground.status !== Image.Loading; interval: 100; onTriggered: root.started = true }
    state: awake ? "awake" : "resting"
    states: [
        State { name: "resting"; PropertyChanges { root.rest: 1; root.soft: 0; root.cutout: true } },
        State { name: "awake"; PropertyChanges { root.rest: 0; root.soft: 1; root.cutout: false } }
    ]
    transitions: [
        Transition {
            to: "awake"
            enabled: root.started
            SequentialAnimation {
                NumberAnimation { target: root; property: "rest"; duration: 550; easing.type: Easing.Bezier; easing.bezierCurve: [0.65, 0, 0.35, 1, 1, 1]   /* Koda motion: between whole-screen states */ }
                PropertyAction { target: root; property: "cutout" }
                NumberAnimation { target: root; property: "soft"; duration: 450; easing.type: Easing.Bezier; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] }
            }
        },
        Transition {
            to: "resting"
            enabled: root.started
            SequentialAnimation {
                NumberAnimation { target: root; property: "soft"; duration: 450; easing.type: Easing.Bezier; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] }
                PropertyAction { target: root; property: "cutout" }
                NumberAnimation { target: root; property: "rest"; duration: 700; easing.type: Easing.Bezier; easing.bezierCurve: [0.65, 0, 0.35, 1, 1, 1]   /* Koda motion: between whole-screen states */ }
            }
        }
    ]
    function activity() {
        // (another screen: wake the one with the login; SDDM's theme settings are one object
        // for all the screens, so that's how they reach each other)
        if (!loginHere) { if (config.kodaWake !== undefined) config.kodaWake = String(Date.now()); return }
        woken = true
        sleepTimer.restart()
    }
    // back to the big clock after 15 seconds with nothing typed (or moved)
    Timer {
        id: sleepTimer
        interval: 15000
        onTriggered: if (password.text === "" && !root.busy) root.woken = false
    }
    // (count: so these update once the models have loaded)
    readonly property var user: users.count > 0 ? users.itemAt(Math.min(userIndex, users.count - 1)) : null
    readonly property var session: sessions.count > 0 ? sessions.itemAt(Math.min(sessionIndex, sessions.count - 1)) : null

    // the people and sessions, read from SDDM's models
    Repeater {
        id: users
        model: userModel
        delegate: Item {
            required property string name
            required property string realName
            required property string icon
            required property int index
        }
    }
    Repeater {
        id: sessions
        model: sessionModel
        delegate: Item {
            required property string name
            required property int index
        }
    }

    function login() {
        if (busy || !user || lockedOut) return
        busy = true
        failed = false
        sddm.login(user.name, password.text, sessionIndex)
    }
    Connections {
        target: sddm
        function onLoginFailed() {
            root.noteFailure()
            root.busy = false
            root.failed = true
            password.text = ""
            shake.restart()
            password.forceActiveFocus()
        }
        // SDDM closes this screen the moment the password is accepted, so there's no time for an
        // animation here: the fly-through plays in the Koda splash, which opens on this view
        function onLoginSucceeded() {
            lockout.failures = 0
            lockout.until = 0
            lockout.sync()
            root.flyAway()
        }
    }

    // ---- the background ----
    Image {
        id: wallpaper
        anchors.fill: parent
        source: config.background ? (config.background.startsWith("/") ? "file://" + config.background : config.background) : ""
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(root.width, root.height)
        asynchronous: true
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: wallpaper
        blurEnabled: true
        blurMax: 64
        blur: root.soft * (1 - root.away) * Number(config.blur !== undefined ? config.blur : 0.85)
        saturation: root.soft * (1 - root.away) * 0.1
    }
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: Number(config.dim !== undefined ? config.dim : 0.3) * root.soft * (1 - root.away)
    }

    component Label: Text {
        color: root.ink
        font.family: root.fontFamily
        renderType: Text.NativeRendering
    }

    // ---- the clock ----
    // Resting (with depth) it is huge, filling the sky, its digits sunk a tenth of their height
    // into the mountains; awake it is smaller, at the top. One animated value, rest (1 → 0), so
    // size and place move together.
    Item {
        id: clock
        anchors.fill: parent
        opacity: 1 - root.away
        transform: AwayZoom { item: clock }
        property date now: new Date()
        Timer { interval: 1000; running: true; repeat: true; onTriggered: clock.now = new Date() }
        readonly property real rest: root.rest
        function mix(a, b) { return a + (b - a) * rest }
        readonly property real gap: mix(root.height * 0.012, root.height * 0.04)   // date ↔ time
        readonly property real skyline: root.skyline * root.height
        // the clock's colour: white awake (on the dimmed blur); resting, white or dark for the sky
        readonly property color ink: root.darkInk ? Qt.rgba(mix(1, 0.1), mix(1, 0.1), mix(1, 0.12), 1) : "white"
        // Resting size: very big, but fitting: the date stays on screen above it, and the time
        // (as wide as it is now, 12:59 or 4:24) within 90% of the width
        TextMetrics { id: timeWidth; font.family: root.fontFamily; font.pixelSize: 100; font.weight: Font.Normal; text: timeLabel.text }
        readonly property real restPx: Math.min(root.height * 0.58,
                                                (skyline - root.height * 0.16) / 0.648,
                                                root.width * 0.9 / Math.max(0.5, timeWidth.advanceWidth / 100 * 0.98))
        Label {
            id: dateLabel
            anchors.horizontalCenter: parent.horizontalCenter
            // just above the tops of the digits (big fonts have room above them)
            y: timeLabel.y + timeLabel.baselineOffset - timeLabel.font.pixelSize * 0.72 - height - clock.gap
            text: Qt.formatDate(clock.now, "dddd, MMMM d")
            font.pixelSize: clock.mix(root.height * 0.024, root.height * 0.042)
            font.weight: clock.rest > 0.5 ? Font.Normal : Font.DemiBold
            color: clock.ink
            opacity: clock.mix(0.85, 0.7)
        }
        Label {
            id: timeLabel
            anchors.horizontalCenter: parent.horizontalCenter
            // 4:24 (or 16:24 with use24h): no AM / PM, like a phone's lock screen
            text: String(config.use24h) === "true" ? Qt.formatTime(clock.now, "HH:mm")
                : ((clock.now.getHours() + 11) % 12 + 1) + ":" + String(clock.now.getMinutes()).padStart(2, "0")
            readonly property real px: clock.mix(root.height * 0.125, clock.restPx)
            color: clock.ink
            font.pixelSize: px
            font.weight: Font.Normal
            opacity: clock.mix(0.9, 0.75)
            // awake: the date's top at 10%; resting: the baseline a tenth of the digits below the skyline
            font.letterSpacing: -px * 0.02
            readonly property real awakeY: root.height * 0.10 + dateLabel.height + clock.gap - (baselineOffset - font.pixelSize * 0.72)
            // a tenth of the digits in the land
            readonly property real restY: clock.skyline + font.pixelSize * 0.72 * 0.10 - baselineOffset
            y: clock.mix(awakeY, restY)
        }
    }

    // the mountains, in front of the clock while it rests
    Image {
        id: foreground
        anchors.fill: parent
        source: root.depthFile
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(root.width, root.height)
        asynchronous: true
        visible: opacity > 0
        opacity: root.depthOn && root.cutout ? 1 : 0
    }

    // ---- you ----
    Column {
        id: card
        opacity: root.soft * (1 - root.away)
        transform: AwayZoom { item: card }
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height * 0.56 - height / 2
        spacing: 14

        // your photo (or your initial)
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 126; height: 126      // (the same as the lock screen's)
            Image {
                id: photo
                anchors.fill: parent
                source: root.user && root.user.icon ? (root.user.icon.startsWith("/") ? "file://" + root.user.icon : root.user.icon) : ""
                sourceSize: Qt.size(252, 252)
                fillMode: Image.PreserveAspectCrop
                visible: false
            }
            Kirigami.ShadowedTexture {
                anchors.fill: parent
                visible: photo.status === Image.Ready
                radius: width / 2
                source: photo
                border.width: 2
                border.color: root.edge
            }
            Rectangle {
                anchors.fill: parent
                visible: photo.status !== Image.Ready
                radius: width / 2
                color: root.glass
                border.color: root.edge
                Label {
                    anchors.centerIn: parent
                    text: root.user ? (root.user.realName || root.user.name).charAt(0).toUpperCase() : ""
                    font.pointSize: 36
                }
            }
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.user ? (root.user.realName || root.user.name) : ""
            font.pointSize: 14          // (as on the lock screen)
        }

        // the password
        Item {
            id: field
            anchors.horizontalCenter: parent.horizontalCenter
            width: 260; height: 38
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: root.glass
                border.color: root.failed ? Qt.rgba(1, 0.45, 0.45, 0.8) : root.edge
                border.width: 1
            }
            TextInput {
                id: password
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 40
                verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password
                passwordCharacter: "●"
                color: root.ink
                font.family: root.fontFamily
                font.pointSize: 11
                enabled: !root.busy && !root.lockedOut
                focus: true
                clip: true
                onAccepted: root.login()
                onTextChanged: if (text !== "") { root.failed = false; root.activity() }
                // A key while resting only wakes it (that key isn't typed: people press one to wake
                // the screen and then type their password); keys after that go into the field.
                Keys.onPressed: event => {
                    // (another screen: the key goes to the one with the login)
                    if (!root.loginHere) {
                        const t = event.key === Qt.Key_Return || event.key === Qt.Key_Enter ? "\r"
                                : event.key === Qt.Key_Backspace ? "\b" : event.text
                        if (config.kodaTyped !== undefined) config.kodaTyped = Date.now() + ":" + t
                        event.accepted = true
                        return
                    }
                    const resting = !root.awake
                    root.activity()
                    event.accepted = resting
                }
                Keys.onEscapePressed: text = ""
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: password.text === ""
                    text: root.busy ? "Logging in…" : "Enter Password"
                    opacity: 0.55
                    font.pointSize: 11
                }
            }
            // log in (shows once something's typed)
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 5
                anchors.verticalCenter: parent.verticalCenter
                width: 28; height: 28; radius: 14
                visible: password.text !== "" && !root.busy
                color: goMouse.containsMouse ? root.glassHover : root.glass
                border.color: root.edge
                Kirigami.Icon { anchors.centerIn: parent; width: 16; height: 16; source: Qt.resolvedUrl("icons/arrow.svg"); isMask: true; color: root.ink }
                MouseArea { id: goMouse; anchors.fill: parent; hoverEnabled: true; onClicked: root.login() }
            }
            SequentialAnimation {   // a wrong password: a little shake
                id: shake
                NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: -12; duration: 50 }
                NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 12; duration: 70 }
                NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: -8; duration: 70 }
                NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 8; duration: 70 }
                NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 0; duration: 50 }
            }
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            // (like a Mac after a restart: the password unlocks your wallet and keyring too, so it
            // is needed here; the lock screen takes your fingerprint after that)
            text: root.lockedOut ? "Too many tries. Try again in " + root.lockoutLeft
                : root.failed ? "Incorrect password" : keyboard.capsLock ? "Caps Lock is on"
                : String(config.fingerprintHint) !== "false" ? "Your password is required to log in after a restart" : " "
            opacity: root.lockedOut || root.failed || keyboard.capsLock ? 0.8 : 0.55
            font.pointSize: 10
        }
    }

    // other people on this computer
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: card.bottom
        anchors.topMargin: 18
        opacity: card.opacity
        transform: AwayZoom { item: otherPeople }
        id: otherPeople
        spacing: 18
        visible: userModel.count > 1
        Repeater {
            model: userModel
            delegate: Item {
                required property string name
                required property string realName
                required property string icon
                required property int index
                width: 64; height: 80
                opacity: index === root.userIndex ? 1 : (otherMouse.containsMouse ? 0.9 : 0.6)
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 44; height: 44; radius: 22
                    color: root.glass
                    border.color: index === root.userIndex ? root.ink : root.edge
                    Label { anchors.centerIn: parent; text: (realName || name).charAt(0).toUpperCase(); font.pointSize: 16 }
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 50
                    width: 64
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: realName || name
                    font.pointSize: 9
                }
                MouseArea { id: otherMouse; anchors.fill: parent; hoverEnabled: true; onClicked: { root.userIndex = index; password.text = ""; password.forceActiveFocus() } }
            }
        }
    }

    // ---- power ----
    // (icons are the theme's own SVGs: the login screen's account has no icon theme)
    component PowerButton: Column {
        id: pb
        width: 96      // (the same for all three, so they're evenly spaced whatever the label)
        property url icon
        property string text
        signal clicked()
        spacing: 6
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 48; height: 48; radius: 24
            color: pbMouse.containsMouse ? root.glassHover : root.glass
            border.color: root.edge
            Kirigami.Icon { anchors.centerIn: parent; width: 26; height: 26; source: pb.icon; isMask: true; color: root.ink }
            MouseArea { id: pbMouse; anchors.fill: parent; hoverEnabled: true; onClicked: pb.clicked() }
        }
        Label { anchors.horizontalCenter: parent.horizontalCenter; text: pb.text; font.pointSize: 9; opacity: 0.85 }
    }
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 36
        spacing: 36
        opacity: card.opacity
        id: powerRow
        transform: AwayZoom { item: powerRow }
        PowerButton { visible: sddm.canSuspend; icon: Qt.resolvedUrl("icons/sleep.svg"); text: "Sleep"; onClicked: sddm.suspend() }
        PowerButton { visible: sddm.canReboot; icon: Qt.resolvedUrl("icons/restart.svg"); text: "Restart"; onClicked: sddm.reboot() }
        PowerButton { visible: sddm.canPowerOff; icon: Qt.resolvedUrl("icons/shutdown.svg"); text: "Shut Down"; onClicked: sddm.powerOff() }
    }

    // ---- the session (Plasma on Wayland, on X11, …), bottom left ----
    Item {
        id: sessionPicker
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 28
        width: sessionLabel.implicitWidth + 28
        height: 30
        visible: sessionModel.count > 1
        opacity: card.opacity
        transform: AwayZoom { item: sessionPicker }
        property bool open: false
        Rectangle { anchors.fill: parent; radius: 15; color: sessionMouse.containsMouse || sessionPicker.open ? root.glassHover : root.glass; border.color: root.edge }
        Label {
            id: sessionLabel
            anchors.centerIn: parent
            text: (root.session ? root.session.name : "") + "  ▴"
            font.pointSize: 9
        }
        MouseArea { id: sessionMouse; anchors.fill: parent; hoverEnabled: true; onClicked: sessionPicker.open = !sessionPicker.open }
        // the choices, above it
        Rectangle {
            visible: sessionPicker.open
            anchors.bottom: parent.top
            anchors.bottomMargin: 8
            anchors.left: parent.left
            width: Math.max(200, choices.implicitWidth + 16)
            height: choices.implicitHeight + 12
            radius: 12
            color: Qt.rgba(0, 0, 0, 0.55)
            border.color: root.edge
            Column {
                id: choices
                x: 8; y: 6
                Repeater {
                    model: sessionModel
                    delegate: Item {
                        required property string name
                        required property int index
                        width: Math.max(184, choiceLabel.implicitWidth + 24)
                        height: 28
                        Rectangle { anchors.fill: parent; radius: 6; color: root.ink; opacity: choiceMouse.containsMouse ? 0.15 : 0 }
                        Label { id: choiceLabel; anchors.verticalCenter: parent.verticalCenter; x: 10; text: (index === root.sessionIndex ? "✓  " : "    ") + name; font.pointSize: 10 }
                        MouseArea { id: choiceMouse; anchors.fill: parent; hoverEnabled: true; onClicked: { root.sessionIndex = index; sessionPicker.open = false; password.forceActiveFocus() } }
                    }
                }
            }
        }
    }

    // logged in: fade to black (the desktop takes over)
    // waking: moving the mouse, or a click (which only wakes, so nothing hidden gets pressed)
    // (the pointer's first report is where it already was, not a movement)
    HoverHandler {
        property point start: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.position
            if (start.x < 0) { start = p; return }
            if (Math.abs(p.x - start.x) + Math.abs(p.y - start.y) > 6) { start = p; root.activity() }
        }
    }
    MouseArea {
        anchors.fill: parent
        enabled: !root.awake
        onPressed: root.activity()
    }

    Rectangle {
        id: curtain
        anchors.fill: parent
        color: "black"
        opacity: 0
    }

    // (the screen with the login takes the keyboard, so typing goes to it whichever screen is first)
    function takeKeyboard() {
        // (the others keep their hidden field focused too, to catch keys and pass them on)
        if (loginHere && Window.window) Window.window.requestActivate()
        password.forceActiveFocus()
    }
    // the screen with the login: what was moved or typed on another screen
    Connections {
        target: config
        enabled: root.loginHere
        function onValueChanged(key, value) {
            if (key === "kodaWake") {
                root.activity()
                root.takeKeyboard()
            } else if (key === "kodaTyped") {
                const t = String(value).slice(String(value).indexOf(":") + 1)
                const resting = !root.awake
                root.activity()
                root.takeKeyboard()
                if (resting) return            // (a key while resting only wakes it, as here)
                if (t === "\r") password.accepted()
                else if (t === "\b") password.text = password.text.slice(0, -1)
                else password.text += t
            }
        }
    }
    Component.onCompleted: Qt.callLater(takeKeyboard)
    onLoginHereChanged: Qt.callLater(takeKeyboard)
    Window.onWindowChanged: Qt.callLater(takeKeyboard)
}
