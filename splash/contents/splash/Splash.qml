/*
    Koda splash: just your wallpaper, at once. With the seamless login the session starts locked
    and Plasma loads behind the lock screen; if you unlock before it's ready, this is what's
    there: the same wallpaper as the lock screen's, until the desktop is ready and the splash
    closes (then the bar and the dock fly in: kodalogin's arrival effect).

    `wallpaper.jpg` next to this file is a screen-sized copy of your desktop's wallpaper, kept
    current by install-splash.sh's path unit.

    SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
    SPDX-License-Identifier: GPL-2.0-or-later
*/
import QtQuick
import "colour.js" as Colour

Rectangle {
    id: root
    // (the wallpaper's average colour: even a first frame drawn before the picture is ready isn't
    // black; it may be the frame you see if you unlock while Plasma starts)
    color: Colour.value
    property int stage     // (set by ksplash as Plasma starts; the window closes when it's done)

    Image {
        anchors.fill: parent
        source: Qt.resolvedUrl("wallpaper.jpg")
        fillMode: Image.PreserveAspectCrop
        // (no sourceSize from the window's size: that's 0 when the first frame is drawn, which left
        // the picture out of it; the file is already screen-sized)
        asynchronous: false     // (on screen at once)
        cache: false
    }
}
