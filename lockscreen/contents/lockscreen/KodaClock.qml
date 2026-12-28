/*
    SPDX-FileCopyrightText: 2016 David Edmundson <davidedmundson@kde.org>
    SPDX-FileCopyrightText: 2026 Jaskeerat Sethi

    SPDX-License-Identifier: LGPL-2.0-or-later
*/
// The Koda clock: the date, then a large time without AM / PM (like the Koda login screen).
import QtQuick
import QtQuick.Layouts

import org.kde.plasma.clock as PlasmaClock
import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

// Resting (with depth) the clock is huge, filling the sky, its digits sunk a tenth of their
// height into the mountains; awake it is smaller. `rest` (1 → 0) moves size and place together;
// the lock screen sets `y` from awakeY / restY(skyline).
Item {
    id: root

    property real rest: 0
    property real fade: 1       // (unlocking: it fades as it zooms away)
    property real screenHeight: 960
    property real screenWidth: 1440
    property real skyline: screenHeight * 0.56     // where the land starts (px)
    property bool darkInk: false                    // a dark clock while resting, on a bright sky
    // the colour: white awake (on the blur); resting, white or dark for the sky
    readonly property color ink: darkInk ? Qt.rgba(mix(1, 0.1), mix(1, 0.1), mix(1, 0.12), 1) : "white"
    // Resting size: very big, but fitting: the date stays on screen above it, and the time (as
    // wide as it is now, 12:59 or 4:24) within 90% of the width
    TextMetrics { id: timeWidth; font.family: time.font.family; font.pixelSize: 100; font.weight: Font.Normal; text: time.text }
    readonly property real restPx: Math.min(screenHeight * 0.58, (skyline - screenHeight * 0.16) / 0.648,
                                            screenWidth * 0.9 / Math.max(0.5, timeWidth.advanceWidth / 100 * 0.98))
    function mix(a, b) { return a + (b - a) * rest }
    // where the top goes: awake (the date at 10%), or resting with the digits on the skyline
    readonly property real awakeY: screenHeight * 0.10
    // (a tenth of the digits in the land)
    function restY(skyline) { return skyline + time.font.pixelSize * 0.72 * 0.10 - time.y - time.baselineOffset }
    readonly property real gap: mix(screenHeight * 0.012, screenHeight * 0.04)   // date ↔ time

    readonly property bool softwareRendering: GraphicsInfo.api === GraphicsInfo.Software
    // 12 hours unless the lock screen's config says use24h=true (it never writes anything)
    readonly property bool use24h: typeof config !== "undefined" && String(config.use24h) === "true"

    implicitWidth: Math.max(date.implicitWidth, time.implicitWidth)
    implicitHeight: time.y + time.implicitHeight
    width: implicitWidth
    height: implicitHeight

    PlasmaComponents3.Label {
        id: date
        anchors.horizontalCenter: parent.horizontalCenter
        text: Qt.formatDate(timeSource.dateTime, "dddd, MMMM d")
        textFormat: Text.PlainText
        color: root.ink
        style: root.softwareRendering ? Text.Outline : Text.Normal
        styleColor: root.softwareRendering ? "black" : "transparent"
        font.pixelSize: root.mix(root.screenHeight * 0.024, root.screenHeight * 0.042)
        font.weight: root.rest > 0.5 ? Font.Normal : Font.DemiBold
        opacity: root.mix(0.85, 0.7) * root.fade
        renderType: Text.NativeRendering
    }
    PlasmaComponents3.Label {
        id: time
        anchors.horizontalCenter: parent.horizontalCenter
        // the tops of the digits just below the date (big fonts have room above them)
        y: date.height + root.gap - (baselineOffset - font.pixelSize * 0.72)
        font.letterSpacing: -px * 0.02
        text: {
            const t = timeSource.dateTime
            return root.use24h ? Qt.formatTime(t, "HH:mm")
                               : ((t.getHours() + 11) % 12 + 1) + ":" + String(t.getMinutes()).padStart(2, "0")
        }
        textFormat: Text.PlainText
        color: root.ink
        style: root.softwareRendering ? Text.Outline : Text.Normal
        styleColor: root.softwareRendering ? "black" : "transparent"
        readonly property real px: root.mix(root.screenHeight * 0.125, root.restPx)
        font.pixelSize: px
        font.weight: Font.Normal
        opacity: root.mix(0.9, 0.75) * root.fade
        renderType: Text.NativeRendering
    }

    PlasmaClock.Clock {
        id: timeSource
        trackSeconds: false
    }
}
