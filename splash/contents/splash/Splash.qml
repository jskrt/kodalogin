/*
    Koda splash: just your wallpaper, at once. With the seamless login the session starts locked
    and Plasma loads behind the lock screen; it can't draw there, so for the second it takes after
    you unlock, this is what's on screen: the same wallpaper as the lock screen's. The bar and
    the dock then fly in (kodalogin's arrival effect).

    The picture is a screen-sized copy of your desktop's wallpaper, with a 1-pixel image of its
    average colour behind it (so even a first frame drawn early isn't black), both in
    ~/.local/share/koda/splash, kept current by koda-setup (koda-splash-wallpaper).

    SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
    SPDX-License-Identifier: GPL-2.0-or-later
*/
import QtQuick
import QtCore

Rectangle {
    id: root
    color: "black"
    property int stage     // (set by ksplash as Plasma starts; the window closes when it's done)
    readonly property string dir: StandardPaths.writableLocation(StandardPaths.GenericDataLocation) + "/koda/splash/"

    // (both load before the first frame: no sizes taken from the window, which is 0 at first)
    Image {
        anchors.fill: parent
        source: root.dir + "colour.png"
        fillMode: Image.Stretch
        asynchronous: false
        cache: false
    }
    Image {
        anchors.fill: parent
        source: root.dir + "wallpaper.jpg"
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: false
    }
}
