/*
    Koda lock screen: Plasma's lock screen with Koda's clock and glass password field
    (the authentication logic is Plasma's, unchanged)

    SPDX-FileCopyrightText: 2014 Aleix Pol Gonzalez <aleixpol@blue-systems.com>
    SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
    SPDX-FileCopyrightText: 2026 Kristen McWilliam <kristen@kde.org>

    SPDX-License-Identifier: GPL-2.0-or-later
*/

pragma ComponentBehavior: Bound

import QtQml
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects

import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.private.accessibility
import org.kde.plasma.workspace.components as PW
import org.kde.plasma.workspace.keyboardlayout as Keyboards
import org.kde.plasma.private.keyboardindicator as KeyboardIndicator
import org.kde.kirigami as Kirigami
import org.kde.kscreenlocker as ScreenLocker
import org.kde.ki18n

import org.kde.plasma.private.sessions
import org.kde.breeze.components
import QtCore
import Qt.labs.folderlistmodel

Item {

    // (Koda) a round glass button with its name under it, as on the login screen
    component KodaAction: Column {
        id: ka
        property url iconSource
        property string iconName
        property string text
        signal clicked()
        width: 96
        spacing: 6
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 48; height: 48; radius: 24
            color: kaMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.14)
            border.color: Qt.rgba(1, 1, 1, 0.22)
            Kirigami.Icon {
                anchors.centerIn: parent; width: 26; height: 26
                source: ka.iconSource.toString() !== "" ? ka.iconSource : ka.iconName
                isMask: true; color: "white"
            }
            MouseArea { id: kaMouse; anchors.fill: parent; hoverEnabled: true; onClicked: ka.clicked() }
        }
        PlasmaComponents3.Label { anchors.horizontalCenter: parent.horizontalCenter; text: ka.text; font.pointSize: 9; opacity: 0.85; color: "white" }
    }
    id: lockScreenUi

    // If we're using software rendering, draw outlines instead of shadows
    // See https://bugs.kde.org/show_bug.cgi?id=398317
    readonly property bool softwareRendering: GraphicsInfo.api === GraphicsInfo.Software
    // Whether we expect a given authenticator to prompt for a credential at all.
    // This is a shortcut around the NoPasswordUnlock.qml screen when dealing with prompt-less authenticators.
    property bool expectingPrompt: false // this is set for real when an authenticator is selected
    // <!* Whether we are expected to visualize the prompt message for the authenticator *>
    property bool showPrompt: false // this is set for real when an authenticator is selected

    function handleMessage(msg) {
        if (!msg) {
            return;
        }
        if (!root.notification) {
            root.notification += msg;
        } else if (root.notification.includes(msg)) {
            root.notificationRepeated();
        } else {
            root.notification += "\n" + msg
        }
        lockScreenRoot.uiVisible = true
    }

    property string pendingPassword

    Kirigami.Theme.inherit: false
    Kirigami.Theme.colorSet: Kirigami.Theme.Complementary

    Connections {
        target: authenticator
        function onFailed(kind) {
            if (kind != 0) { // if this is coming from the noninteractive authenticators
                return;
            }
            const msg = i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:status", "Unlocking failed");
            lockScreenUi.handleMessage(msg);
            root.clearPassword();
            if (lockScreenRoot.primary) authenticator.startAuthenticating();   // (Koda: one screen restarts it)
            notificationRemoveTimer.restart();
            rejectPasswordAnimation.start();
        }

        function onSucceeded() {
            // This is important. It stops the all pending authentication processes, preventing timeouts etc.
            authenticator.stopAuthenticating()

            // (Koda: everything zooms toward you and fades, the blur clears, then it closes)
            if (!lockScreenUi.expectingPrompt || authenticator.hadPrompt) {
                lockScreenRoot.leave()
            } else {
                mainStack.replace(null, Qt.resolvedUrl("NoPasswordUnlock.qml"),
                    {
                        userListModel: users
                    },
                    StackView.Immediate,
                );
                mainStack.forceActiveFocus();
            }
        }

        function onInfoMessageChanged() {
            lockScreenUi.handleMessage(authenticator.infoMessage);
        }

        function onErrorMessageChanged() {
            lockScreenUi.handleMessage(authenticator.errorMessage);
        }

        function onPromptChanged() {
            lockScreenUi.handleMessage(authenticator.prompt);
        }
        function onPromptForSecretChanged() {
            mainBlock.showPassword = false;
            mainBlock.mainPasswordBox.forceActiveFocus();
            if (lockScreenUi.showPrompt) {
                lockScreenUi.handleMessage(authenticator.promptForSecret);
            }
        }
    }

    SessionManagement {
        id: sessionManagement
    }

    AccessibilityStatus {
        id: accessibilityStatus
    }

    KeyboardIndicator.KeyState {
        id: capsLockState
        key: Qt.Key_CapsLock
    }

    Connections {
        target: sessionManagement
        function onAboutToSuspend() {
            root.clearPassword();
        }
    }

    RejectPasswordAnimation {
        id: rejectPasswordAnimation
        target: mainBlock
    }

    MouseArea {
        id: lockScreenRoot

        property bool uiVisible: false
        // (Koda) the primary screen's lock screen is the one with the password field; the others
        // stay the clock, and send anything done on them to it
        // (the laptop's own screen if it's on, else the primary one)
        function isBuiltIn(name) { return /^(eDP|LVDS|DSI)/.test(name) }
        readonly property bool primary: Qt.application.screens.length < 2
            || (Qt.application.screens.some(s => isBuiltIn(s.name)) ? isBuiltIn(Screen.name) : Screen.name === Qt.application.screens[0].name)
        Connections {
            target: PasswordSync
            enabled: lockScreenRoot.primary
            function onWake() { lockScreenRoot.uiVisible = true }
            function onTyped(text) {
                lockScreenRoot.uiVisible = true
                const box = mainBlock.mainPasswordBox
                if (text === "\r") box.accepted()
                else if (text === "\b") box.text = box.text.slice(0, -1)
                else box.text += text
                box.forceActiveFocus()
            }
        }
        // Koda: with depth, waking is two steps so the clock never shows in front of the
        // mountains: it rises out from behind them (still sharp), then the cutout goes (unseen,
        // it is the same picture) and the fader blurs and shows the password. Resting is the
        // reverse. Without depth the fader simply follows uiVisible.
        property bool faderOn: false
        property real rest: 0
        property bool cutout: false
        // Unlocked: the clock, you and the buttons zoom toward you and fade, the blur clears to the
        // plain wallpaper (the desktop's), and then the lock screen closes onto the desktop behind
        property bool leaving: false
        property real away: 1      // (0 once it has arrived: see launchAnimation)
        readonly property real awayScale: 1 + away * 0.45
        function leave() {
            if (leaving) return
            leaving = true
            launchAnimation.stop()      // (unlocked while it was still arriving)
            opacity = 1
            awayAnim.start()
        }
        // Then tell the screen locker we're unlocked ("Unlocked" on our standard output, which it
        // reads). KWin drops this screen the moment it unlocks, so this comes after the zoom-away,
        // when only the plain wallpaper is left, the same as the desktop's: there's no black between
        // this screen closing and the unlock. (Needs QML_XHR_ALLOW_FILE_WRITE=1 in KWin's
        // environment: koda-setup sets it. Without it, quitting unlocks, as before.)
        function tellReady() {
            try {
                const tell = new XMLHttpRequest()
                tell.open("PUT", StandardPaths.writableLocation(StandardPaths.RuntimeLocation) + "/koda-lock-ready")
                tell.send("ready\n")
            } catch (e) {}
        }
        function tellUnlocked() {
            try {
                const tell = new XMLHttpRequest()
                tell.open("PUT", "file:///dev/stdout")
                tell.send("Unlocked\n")
            } catch (e) {}
        }
        SequentialAnimation {
            id: awayAnim
            NumberAnimation { target: lockScreenRoot; property: "away"; to: 1; duration: 650; easing.type: Easing.Bezier; easing.bezierCurve: [0.65, 0, 0.35, 1, 1, 1]   /* Koda motion: between whole-screen states */ }
            ScriptAction { script: lockScreenRoot.tellUnlocked() }
            PauseAnimation { duration: 250 }
            ScriptAction { script: Qt.quit() }
        }
        state: leaving ? "awake" : config.alwaysShowClock && !uiVisible ? "resting" : "awake"
        states: [
            State { name: "resting"; PropertyChanges { lockScreenRoot.rest: 1; lockScreenRoot.cutout: true; lockScreenRoot.faderOn: false } },
            State { name: "awake"; PropertyChanges { lockScreenRoot.rest: 0; lockScreenRoot.cutout: false; lockScreenRoot.faderOn: lockScreenRoot.uiVisible && !lockScreenRoot.leaving } }
        ]
        transitions: [
            Transition {
                from: "resting"; to: "awake"
                SequentialAnimation {
                    NumberAnimation { target: lockScreenRoot; property: "rest"; duration: 550; easing.type: Easing.Bezier; easing.bezierCurve: [0.65, 0, 0.35, 1, 1, 1]   /* Koda motion: between whole-screen states */ }
                    PropertyAction { target: lockScreenRoot; properties: "cutout,faderOn" }
                }
            },
            Transition {
                from: "awake"; to: "resting"
                SequentialAnimation {
                    PropertyAction { target: lockScreenRoot; property: "faderOn" }
                    PauseAnimation { duration: Kirigami.Units.veryLongDuration * 2 }
                    PropertyAction { target: lockScreenRoot; property: "cutout" }
                    NumberAnimation { target: lockScreenRoot; property: "rest"; duration: 700; easing.type: Easing.Bezier; easing.bezierCurve: [0.65, 0, 0.35, 1, 1, 1]   /* Koda motion: between whole-screen states */ }
                }
            }
        ]
        property bool seenPositionChange: false
        property bool blockUI: containsMouse && (mainStack.depth > 1 || mainBlock.mainPasswordBox.text.length > 0 || Keyboards.KWinVirtualKeyboard.visible)

        x: parent.x
        y: parent.y
        width: parent.width
        height: parent.height
        hoverEnabled: true
        cursorShape: uiVisible || !primary ? Qt.ArrowCursor : Qt.BlankCursor
        drag.filterChildren: true
        onPressed: uiVisible = true;
        onPositionChanged: {
            uiVisible = seenPositionChange;
            seenPositionChange = true;
        }
        onUiVisibleChanged: {
            // (Koda) not here: on the primary screen. The other screens never start or stop the
            // password check either: it's one for all of them, and stopping it here killed the
            // primary screen's (Enter then did nothing for a few seconds)
            if (!primary) {
                if (uiVisible) {
                    uiVisible = false;
                    PasswordSync.wake();
                }
                return;
            }
            if (uiVisible) {
                Window.window.requestActivate();
            }

            if (blockUI) {
                fadeoutTimer.running = false;
            } else if (uiVisible) {
                fadeoutTimer.restart();
            }
            if (uiVisible) {
                authenticator.startAuthenticating();
            } else {
                authenticator.stopAuthenticating();
            }
        }

        Timer { // heart beat keeping the backend active for as long as we are in visible state
            interval: 1000
            running: !authenticator.unlocked && parent.uiVisible && lockScreenRoot.primary
            repeat: true
            onTriggered: authenticator.startAuthenticating()
        }

        onBlockUIChanged: {
            if (blockUI) {
                fadeoutTimer.running = false;
                uiVisible = true;
            } else {
                fadeoutTimer.restart();
            }
        }
        ScreenLocker.ActiveScreenMonitor {
            id: activeScreenMonitor
            lockscreenState: ScreenLocker.LockscreenState
            window: lockScreenRoot.Window.window
            // (Koda: the primary screen's stays up while the pointer is on another screen)
            onActiveChanged: {}
        }
        Keys.onEscapePressed: {
            // If the escape key is pressed, kscreenlocker will turn off the screen.
            // We do not want to show the password prompt in this case.
            if (uiVisible) {
                uiVisible = false;
                if (Keyboards.KWinVirtualKeyboard.visible) {
                    Keyboards.KWinVirtualKeyboard.active = false;
                }
                root.clearPassword();
            }
        }
        Keys.onPressed: event => {
            if (!primary) {   // (Koda: typed on another screen: into the primary one's password field)
                const t = event.key === Qt.Key_Return || event.key === Qt.Key_Enter ? "\r" : event.key === Qt.Key_Backspace ? "\b" : event.text;
                if (t.length) PasswordSync.typed(t); else PasswordSync.wake();
                event.accepted = true;
                return;
            }
            uiVisible = true;
            event.accepted = false;
        }
        Timer {
            id: fadeoutTimer
            interval: 15000   // (Koda: 15 s, as on the login screen)
            onTriggered: {
                if (!lockScreenRoot.blockUI) {
                    mainBlock.mainPasswordBox.showPassword = false;
                    lockScreenRoot.uiVisible = false;
                }
            }
        }
        Timer {
            id: notificationRemoveTimer
            interval: 3000
            onTriggered: root.notification = ""
        }

        // (Koda: locking, KWin hides the desktop at once; when the wallpaper has loaded it fades up
        // from that black (the desktop's own background), and the clock and the rest arrive from your
        // side, settling into place: the unlock's zoom in reverse)
        opacity: 0
        ParallelAnimation {
            id: launchAnimation
            SequentialAnimation {
                // (short: under koda-lock's wallpaper nobody sees it; the clock and the rest still arrive)
                NumberAnimation { target: lockScreenRoot; property: "opacity"; to: 1; duration: 60; easing.type: Easing.Bezier; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] }
                // drawn: koda-lock (the crossfade, on screen above this one through the lock) can go
                ScriptAction { script: lockScreenRoot.tellReady() }
            }
            NumberAnimation { target: lockScreenRoot; property: "away"; from: 1; to: 0; duration: 700; easing.type: Easing.Bezier; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]   /* Koda motion: arriving */ }
        }
        function arrive() { if (!launchAnimation.running && opacity === 0) launchAnimation.start() }
        Connections {
            target: wallpaper
            ignoreUnknownSignals: true
            function onLoadingChanged() { if (!wallpaper.loading) lockScreenRoot.arrive() }
        }
        Timer { running: true; interval: 500; onTriggered: lockScreenRoot.arrive() }   // (if it never says)
        Component.onCompleted: if (wallpaper.loading === false) arrive()

        WallpaperFader {
            anchors.fill: parent
            state: lockScreenRoot.faderOn ? "on" : "off"
            mainStack: mainStack
            footer: footer
            clock: clock
            alwaysShowClock: config.alwaysShowClock && !config.hideClockWhenIdle

            Component.onCompleted: source = wallpaper
        }

        // (Koda: no shadow behind the clock; WallpaperFader still sets this one's opacity)
        Item {
            id: clockShadow
            visible: false
        }

        KodaClock {   // (Koda: the date, then the time, near the top)
            id: clock
            property Item shadow: clockShadow
            visible: config.alwaysShowClock
            anchors.horizontalCenter: parent.horizontalCenter
            // with a depth picture it rests, huge, among the mountains until you wake the screen
            screenHeight: lockScreenRoot.height
            screenWidth: lockScreenRoot.width
            skyline: depth.skyline * lockScreenRoot.height
            darkInk: depth.darkInk
            rest: lockScreenRoot.rest
            fade: 1 - lockScreenRoot.away
            transform: Scale {
                origin.x: lockScreenRoot.width / 2 - clock.x
                origin.y: lockScreenRoot.height / 2 - clock.y
                xScale: lockScreenRoot.awayScale; yScale: lockScreenRoot.awayScale
            }
            y: mix(awakeY, restY(skyline))
        }

        // Depth (like an iPhone's lock screen): the wallpaper's land, cut out by tools/koda-depth.py,
        // drawn again in front of the clock so the mountains hide part of it. The cutout is found by
        // the wallpaper's name: ~/.local/share/koda/depth/<md5 of its URL>@<skyline>.png
        QtObject {
            id: depth
            readonly property string image: wallpaper && wallpaper.configuration ? String(wallpaper.configuration.Image || "") : ""
            // cropped to fill (the default) is the only way it lines up with the screen
            readonly property bool cropped: !wallpaper || !wallpaper.configuration || wallpaper.configuration.FillMode === undefined
                                            || Number(wallpaper.configuration.FillMode) === 2
            readonly property string file: depthFiles.count > 0 ? String(depthFiles.get(0, "fileUrl")) : ""
            // the name says how far down the skyline is ("none": nothing in front) and the clock's
            // colour for that sky: <md5>@<skyline|none>@<light|dark>.png, from tools/koda-depth.py
            readonly property var parts: file.match(/@([0-9.]+|none)@(light|dark)\.png$/)
            readonly property bool hasSkyline: parts !== null && parts[1] !== "none"
            readonly property bool on: hasSkyline && cropped && foreground.status === Image.Ready && config.alwaysShowClock
            // where the clock rests: on the skyline, or (no depth) the middle of the screen
            readonly property real skyline: on ? Number(parts[1]) : 0.56
            readonly property bool darkInk: parts !== null && parts[2] === "dark"
        }
        FolderListModel {
            id: depthFiles
            folder: StandardPaths.writableLocation(StandardPaths.GenericDataLocation) + "/koda/depth"
            nameFilters: depth.image !== "" ? [Qt.md5(depth.image) + "@*.png"] : ["-"]
            showDirs: false
        }
        Image {
            id: foreground
            anchors.fill: parent
            source: depth.file
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            smooth: true
            visible: opacity > 0
            opacity: depth.on && lockScreenRoot.cutout ? 1 : 0
        }

        ListModel {
            id: users

            Component.onCompleted: {
                users.append({
                    name: kscreenlocker_userName,
                    realName: kscreenlocker_userName,
                    icon: kscreenlocker_userImage !== ""
                          ? "file://" + kscreenlocker_userImage.split("/").map(encodeURIComponent).join("/")
                          : "",
                })
            }
        }

        Connections {
            target: authenticator
            function onPamTimeoutChanged(): void {
                if (!authenticator.pamTimeout && lockScreenUi.pendingPassword.length > 0) {
                    authenticator.respond(lockScreenUi.pendingPassword);
                    lockScreenUi.pendingPassword = "";
                    mainBlock.enabled = true;
                }
            }
        }

        StackView {
            id: mainStack
            transform: Scale {   // (Koda: zooms toward you as it unlocks)
                origin.x: lockScreenRoot.width / 2 - mainStack.x
                origin.y: lockScreenRoot.height / 2 - mainStack.y
                xScale: lockScreenRoot.awayScale; yScale: lockScreenRoot.awayScale
            }
            anchors {
                left: parent.left
                right: parent.right
            }
            height: lockScreenRoot.height + Kirigami.Units.gridUnit * 3
            focus: true //StackView is an implicit focus scope, so we need to give this focus so the item inside will have it

            // this isn't implicit, otherwise items still get processed for the scenegraph
            visible: opacity > 0

            initialItem: MainBlock {
                id: mainBlock
                lockScreenUiVisible: lockScreenRoot.uiVisible

                showUserList: userList.y + mainStack.y > 0

                StackView.onStatusChanged: {
                    // prepare for presenting again to the user
                    if (StackView.status === StackView.Activating) {
                        mainPasswordBox.clear();
                        mainPasswordBox.focus = true;
                        root.notification = "";
                    }
                }
                userListModel: users

                authenticationTypeItem: RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    visible: authenticationTypeRepeater.count > 1

                    Repeater {
                        id: authenticationTypeRepeater
                        model: ScreenLocker.AuthenticatorModel

                        delegate: PlasmaComponents3.Button {
                            required property int type
                            required property string iconName
                            required property bool passwordField
                            required property bool expectingPrompt
                            required property string tooltip
                            required property bool showPrompt
                            required property bool functional

                            onFunctionalChanged: {
                                if (functional) {
                                    return
                                }
                                root.notification = ""
                                mainBlock.passwordInputVisible = false
                                lockScreenUi.handleMessage(KI18n.i18ndc(
                                    "plasma_shell_org.kde.plasma.desktop",
                                    "@info:status",
                                    "This authentication method is not functioning correctly. Please try another method, and check your system configuration."))
                            }

                            // Be careful if you remove this to ensure defunct handling is present in all scenarios (e.g. onClicked)
                            enabled: functional
                            icon.name: iconName
                            icon.color: functional ? undefined : Kirigami.Theme.negativeTextColor
                            checked: authenticator.authenticator === type
                            onClicked: {
                                authenticator.authenticator = type
                                root.notification = ""
                                mainBlock.passwordInputVisible = passwordField
                                lockScreenUi.expectingPrompt = expectingPrompt
                                lockScreenUi.showPrompt = showPrompt
                            }

                            PlasmaComponents3.ToolTip.text: tooltip
                            PlasmaComponents3.ToolTip.delay: Kirigami.Units.toolTipDelay
                            PlasmaComponents3.ToolTip.visible: hovered

                            Component.onCompleted: {
                                if (checked) {
                                    clicked()
                                }
                            }
                        }
                    }
                }

                notificationMessage: {
                    const parts = [];
                    if (capsLockState.locked) {
                        parts.push(i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:status", "Caps Lock is on"));
                    }
                    if (accessibilityStatus.slowKeysEnabled) {
                        parts.push(i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:status", "Slow Keys are enabled"));
                    }
                    if (root.notification) {
                        parts.push(root.notification);
                    }
                    return parts.join(" • ");
                }

                onPasswordResult: password => {
                    if (authenticator.pamTimeout) {
                        lockScreenUi.pendingPassword = password
                        mainBlock.enabled = false
                    } else {
                        authenticator.respond(password)
                    }
                }

                actionItems: [
                    KodaAction {
                        Layout.alignment: Qt.AlignHCenter | Qt.AlignTop
                        text: "Sleep"
                        iconSource: Qt.resolvedUrl("sleep.svg")
                        onClicked: sessionManagement.suspend()
                        visible: false   // (Koda: a Mac's lock screen has no such buttons; they're on the login screen)
                    },
                    KodaAction {
                        Layout.alignment: Qt.AlignHCenter | Qt.AlignTop
                        text: "Hibernate"
                        iconName: "system-suspend-hibernate-symbolic"
                        onClicked: sessionManagement.hibernate()
                        visible: false   // (Koda: a Mac's lock screen has no such buttons; they're on the login screen)
                    },
                    KodaAction {
                        Layout.alignment: Qt.AlignHCenter | Qt.AlignTop
                        text: "Switch User"
                        iconSource: Qt.resolvedUrl("switch-user.svg")
                        onClicked: {
                            sessionManagement.switchUser();
                        }
                        visible: false   // (Koda: a Mac's lock screen has no such buttons; they're on the login screen)
                    }
                ]

                Loader {
                    Layout.topMargin: Kirigami.Units.smallSpacing // some distance to the password field
                    Layout.fillWidth: true
                    Layout.preferredHeight: item ? item.implicitHeight : 0
                    active: config.showMediaControls
                    source: "MediaControls.qml"
                }
            }
        }

        Loader {
            z: 2
            active: root.viewVisible
            source: "LockOsd.qml"
            anchors {
                horizontalCenter: parent.horizontalCenter
                bottom: parent.bottom
                bottomMargin: Kirigami.Units.gridUnit
            }
        }

        // Note: Containment masks stretch clickable area of their buttons to
        // the screen edges, essentially making them adhere to Fitts's law.
        // Due to virtual keyboard button having an icon, buttons may have
        // different heights, so fillHeight is required.
        //
        // Note for contributors: Keep this in sync with SDDM Main.qml footer.
        RowLayout {
            id: footer
            transform: Scale {   // (Koda: zooms toward you as it unlocks)
                origin.x: lockScreenRoot.width / 2 - footer.x
                origin.y: lockScreenRoot.height / 2 - footer.y
                xScale: lockScreenRoot.awayScale; yScale: lockScreenRoot.awayScale
            }
            anchors {
                bottom: parent.bottom
                left: parent.left
                right: parent.right
                margins: Kirigami.Units.smallSpacing
            }
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents3.ToolButton {
                id: virtualKeyboardButton
                visible: false      // (Koda: not on the login screen either; the keyboard comes up by itself where there's no keyboard)

                focusPolicy: Qt.TabFocus
                text: i18ndc("plasma_shell_org.kde.plasma.desktop", "Button to show/hide virtual keyboard", "Virtual Keyboard")
                icon.name: Keyboards.KWinVirtualKeyboard.visible ? "input-keyboard-virtual-on" : "input-keyboard-virtual-off"
                onClicked: {
                    if (Keyboards.KWinVirtualKeyboard.visible) {
                        Keyboards.KWinVirtualKeyboard.active = false;
                    } else {
                        // Otherwise the password field loses focus and on-screen keyboard
                        // keystrokes get eaten
                        mainBlock.mainPasswordBox.forceActiveFocus();
                        Keyboards.KWinVirtualKeyboard.forceActivate();
                    }
                }

                Layout.fillHeight: true
                containmentMask: Item {
                    parent: virtualKeyboardButton
                    anchors.fill: parent
                    anchors.leftMargin: -footer.anchors.margins
                    anchors.bottomMargin: -footer.anchors.margins
                }
            }

            PlasmaComponents3.ToolButton {
                id: keyboardButton

                focusPolicy: Qt.TabFocus
                Accessible.description: i18ndc("plasma_shell_org.kde.plasma.desktop", "Button to change keyboard layout", "Switch layout")
                icon.name: "input-keyboard"

                PW.KeyboardLayoutSwitcher {
                    id: keyboardLayoutSwitcher

                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                }

                text: keyboardLayoutSwitcher.layoutNames.longName
                onClicked: keyboardLayoutSwitcher.keyboardLayout.switchToNextLayout()

                visible: keyboardLayoutSwitcher.hasMultipleKeyboardLayouts

                Layout.fillHeight: true
                containmentMask: Item {
                    parent: keyboardButton
                    anchors.fill: parent
                    anchors.leftMargin: virtualKeyboardButton.visible ? 0 : -footer.anchors.margins
                    anchors.bottomMargin: -footer.anchors.margins
                }
            }

            Item {
                Layout.fillWidth: true
            }

            Battery { visible: false }   // (Koda: as on the login screen; the bar shows it)
        }
    }
}
