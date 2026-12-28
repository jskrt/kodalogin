/*
    Koda arrival: how the desktop appears when you unlock (which, with the seamless login, is
    also how you log in).

    The Koda lock screen zooms away and then tells the screen locker it's unlocked; KWin drops it
    at that moment. Its last frame (the plain wallpaper, the same as the desktop's) is held on
    screen until the desktop behind it has been drawn (at boot Plasma can't draw while locked,
    so that's when its splash closes), then fades onto it. Then the bar and the dock fly in from your side of the screen: they start big, as if just in
       front of you, and settle onto it, the dock a beat after the bar. Once per unlock, when the
       desktop is really there: at the unlock, or, if Plasma is still starting (its splash is up),
       when the splash closes. A bar or dock that only starts just after still flies in as it
       appears. Meta+Ctrl+Shift+A replays it.

    SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
    SPDX-License-Identifier: GPL-2.0-or-later
*/
"use strict";

const flying = /kodabar|searchdock/i;     // the bar (kodabar) and the dock (searchdock)
const splashClass = /ksplash/i;
const lockClass = /kscreenlocker_greet/i;

// how big they start (in front of you) and how long they take to land
const startScale = 1.8;
const duration = 750;

let splashUp = false;
let locked = false;
let held = [];              // the lock screen's last frame, held until the desktop is drawn
let releasePending = false; // unlocked while Plasma was still starting: release when its splash closes
let arrivedAt = 0;

function fly(window, delay) {
    animate({
        window: window,
        duration: duration,
        delay: delay,
        curve: QEasingCurve.OutCubic,
        animations: [
            { type: Effect.Scale, from: startScale },
            // (visible early, so you see them coming down onto the screen)
            { type: Effect.Opacity, from: 0, duration: duration * 0.3, curve: QEasingCurve.OutQuad }
        ]
    });
}

function arrive() {
    arrivedAt = Date.now();
    let delay = 0;
    // the bar first (kodabar), then the dock
    const windows = effects.stackingOrder.filter(w => flying.test(w.windowClass) && w.visible);
    windows.sort((a, b) => (/kodabar/i.test(b.windowClass) ? 1 : 0) - (/kodabar/i.test(a.windowClass) ? 1 : 0));
    for (const w of windows) {
        fly(w, delay);
        delay += 120;
    }
    console.info("kodaarrival: flew in " + windows.map(w => w.windowClass).join(", "));
}

// the desktop is there: the held lock screen (the same wallpaper) fades away onto it, and the bar
// and the dock fly in
function release() {
    releasePending = false;
    for (const h of held) {
        animate({ window: h.window, duration: 300, curve: QEasingCurve.OutQuad,
                  animations: [{ type: Effect.Opacity, from: 1, to: 0 }] });
        cancel(h.animation);
    }
    held = [];
    arrive();
}

// At the unlock, always: the bar and the dock sit above everything else, the splash included, so
// even while Plasma is still drawing the desktop under the splash (at boot) they're already on
// screen; waiting for the splash to close made them show, then vanish and fly in again.
function releaseWhenReady() {
    release();
}

effects.windowAdded.connect(window => {
    if (splashClass.test(window.windowClass)) splashUp = true;
    else if (Date.now() - arrivedAt < 20000 && flying.test(window.windowClass)) fly(window, 0);
});

effects.windowClosed.connect(window => {
    if (/lock|splash/i.test(window.windowClass))
        console.info("kodaarrival: closed " + window.windowClass + " locked=" + locked + " splashUp=" + splashUp);
    if (lockClass.test(window.windowClass)) {
        // KWin drops the lock screen at the unlock: keep its last frame (the plain wallpaper, after
        // the zoom-away) on screen until the desktop behind it has been drawn
        held.push({ window: window, animation: animate({
            window: window, duration: 20000,
            animations: [{ type: Effect.Opacity, from: 1, to: 1 }] }) });
        if (!locked) releaseWhenReady();
    } else if (splashClass.test(window.windowClass)) {
        splashUp = false;
        if (releasePending) release();
    }
});

effects.screenLockingChanged.connect(isLocked => {
    console.info("kodaarrival: screen " + (isLocked ? "locked" : "unlocked") + " held=" + held.length + " splashUp=" + splashUp);
    locked = isLocked;
    // KWin doesn't report the lock screen's windows closing to effects, so the unlock is the cue:
    // the lock screen has just zoomed away, leaving the plain wallpaper, the same as the desktop's
    if (!isLocked) releaseWhenReady();
});

registerShortcut("Koda arrival (replay)", "Koda arrival: replay the bar and dock flying in",
                 "Meta+Ctrl+Shift+A", () => arrive());
