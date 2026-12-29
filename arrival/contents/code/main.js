/*
    Koda arrival: how the desktop appears when you unlock (which, with the seamless login, is
    also how you log in).

    The Koda lock screen zooms away and then tells the screen locker it's unlocked; KWin drops it
    at that moment. Its last frame (the plain wallpaper, the same as the desktop's) is held on
    screen until the desktop behind it has been drawn (at boot Plasma can't draw while locked,
    so that's when its splash closes), then fades onto it. The bar and the dock fly in by
    themselves (kodabar, searchdock), each on its own screen.
*/
"use strict";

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

// The bar and the dock fly in by themselves now (kodabar, searchdock), each inside its own
// window: that keeps every screen's on its own screen (scaled here, the windows reached onto the
// next screen). This only holds the lock screen until the desktop is drawn.
function arrive() {
    arrivedAt = Date.now();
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


