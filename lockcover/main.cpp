/*
    koda-lock: locks the screen with a crossfade.

    Locking, KWin stops drawing everything but the lock screen at once, and the lock screen takes a
    moment to start: the screen goes black in between. koda-lock covers that: it fades the lock
    screen's wallpaper in over the desktop (the crossfade), locks, and stays on screen through the
    lock (KDE's "show above the lock screen" protocol, kde_lockscreen_overlay_v1) until the Koda
    lock screen says it's drawn (it writes $XDG_RUNTIME_DIR/koda-lock-ready), then fades away,
    leaving the lock screen with its clock arriving. It never takes clicks or keys, and gives up
    after 3 seconds whatever happens.

    SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
    SPDX-License-Identifier: GPL-3.0-or-later
*/
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickView>
#include <QScreen>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <qpa/qplatformnativeinterface.h>

#include <KConfigGroup>
#include <KSharedConfig>
#include <LayerShellQt/Window>

#include <wayland-client.h>
#include "kde-lockscreen-overlay-v1-client.h"

namespace {

// the lock screen's wallpaper (as the lock screen shows it)
QUrl lockWallpaper()
{
    const auto config = KSharedConfig::openConfig(QStringLiteral("kscreenlockerrc"));
    const QString image = config->group(QStringLiteral("Greeter")).group(QStringLiteral("Wallpaper"))
                              .group(QStringLiteral("org.kde.image")).group(QStringLiteral("General"))
                              .readEntry("Image", QString());
    return image.isEmpty() ? QUrl() : QUrl(image);
}

const char *kQml = R"(
import QtQuick
Rectangle {
    id: root
    color: "black"
    opacity: 0
    Image {
        anchors.fill: parent
        source: wallpaper
        sourceSize: Qt.size(screenWidth, screenHeight)
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: false
    }
    NumberAnimation on opacity { id: fadeIn; to: 1; duration: 140; easing.type: Easing.OutQuad; running: false }
    NumberAnimation on opacity { id: fadeOut; to: 0; duration: 200; easing.type: Easing.OutQuad; running: false }
    function show() { fadeIn.start() }
    function hide() { fadeOut.start() }
}
)";

struct Overlay {
    kde_lockscreen_overlay_v1 *manager = nullptr;
};

void registryGlobal(void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t)
{
    if (qstrcmp(interface, kde_lockscreen_overlay_v1_interface.name) == 0) {
        static_cast<Overlay *>(data)->manager = static_cast<kde_lockscreen_overlay_v1 *>(
            wl_registry_bind(registry, name, &kde_lockscreen_overlay_v1_interface, 1));
    }
}
void registryGlobalRemove(void *, wl_registry *, uint32_t) {}
const wl_registry_listener kRegistryListener = {registryGlobal, registryGlobalRemove};

} // namespace

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    app.setDesktopFileName(QStringLiteral("io.github.jskrt.koda-lock"));
    auto *native = QGuiApplication::platformNativeInterface();

    auto lock = [] {
        QDBusConnection::sessionBus().call(QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
            QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("Lock")), QDBus::NoBlock);
    };
    if (QGuiApplication::platformName() != QLatin1String("wayland")) {
        lock();
        return 0;
    }

    // the "show above the lock screen" protocol, on our own event queue
    auto *display = static_cast<wl_display *>(native->nativeResourceForIntegration("wl_display"));
    Overlay overlay;
    wl_event_queue *queue = display ? wl_display_create_queue(display) : nullptr;
    if (queue) {
        auto *wrapped = static_cast<wl_display *>(wl_proxy_create_wrapper(display));
        wl_proxy_set_queue(reinterpret_cast<wl_proxy *>(wrapped), queue);
        wl_registry *registry = wl_display_get_registry(wrapped);
        wl_registry_add_listener(registry, &kRegistryListener, &overlay);
        wl_display_roundtrip_queue(display, queue);
        wl_proxy_wrapper_destroy(wrapped);
    }
    if (!overlay.manager) {     // (no way to stay up through the lock: just lock)
        lock();
        return 0;
    }

    // the lock screen says it's drawn by writing this file
    const QString ready = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + QStringLiteral("/koda-lock-ready");
    QFile::remove(ready);

    const QUrl wallpaper = lockWallpaper();
    QList<QQuickView *> views;
    for (QScreen *screen : QGuiApplication::screens()) {
        auto *view = new QQuickView;
        view->setScreen(screen);
        view->setColor(Qt::transparent);
        view->setFlag(Qt::WindowTransparentForInput);   // never takes clicks
        view->rootContext()->setContextProperty(QStringLiteral("wallpaper"), wallpaper);
        view->rootContext()->setContextProperty(QStringLiteral("screenWidth"), screen->size().width());
        view->rootContext()->setContextProperty(QStringLiteral("screenHeight"), screen->size().height());
        view->setResizeMode(QQuickView::SizeRootObjectToView);
        auto *component = new QQmlComponent(view->engine(), view);
        component->setData(QByteArray(kQml), QUrl());
        view->setContent(QUrl(), component, component->create(view->rootContext()));
        view->create();
        auto *layer = LayerShellQt::Window::get(view);
        layer->setScope(QStringLiteral("koda-lock"));
        layer->setLayer(LayerShellQt::Window::LayerOverlay);
        layer->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop | LayerShellQt::Window::AnchorBottom
                                                        | LayerShellQt::Window::AnchorLeft | LayerShellQt::Window::AnchorRight));
        layer->setExclusiveZone(-1);
        layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);   // never takes keys
        layer->setWantsToBeOnActiveScreen(false);
        layer->setScreen(screen);
        view->resize(screen->size());
        view->show();
        // before its first frame: may stay on screen once locked
        if (auto *surface = static_cast<wl_surface *>(native->nativeResourceForWindow("surface", view))) {
            kde_lockscreen_overlay_v1_allow(overlay.manager, surface);
            wl_display_flush(display);
        }
        views.append(view);
    }

    auto call = [&views](const char *method) {
        for (QQuickView *view : std::as_const(views)) {
            if (view->rootObject()) {
                QMetaObject::invokeMethod(view->rootObject(), method);
            }
        }
    };
    // 1. the wallpaper fades in over the desktop; 2. lock; 3. when the lock screen is drawn, fade
    // away; and never more than 3 s on screen
    // (quick: the lock comes as soon as the wallpaper covers the desktop)
    QTimer::singleShot(0, &app, [&] { call("show"); });
    QTimer::singleShot(150, &app, lock);
    auto *poll = new QTimer(&app);
    poll->setInterval(25);
    QObject::connect(poll, &QTimer::timeout, &app, [&, poll] {
        if (QFile::exists(ready)) {
            poll->stop();
            QFile::remove(ready);
            call("hide");
            QTimer::singleShot(260, &app, &QGuiApplication::quit);
        }
    });
    QTimer::singleShot(150, poll, qOverload<>(&QTimer::start));
    QTimer::singleShot(3000, &app, [&] { call("hide"); QTimer::singleShot(260, &app, &QGuiApplication::quit); });
    return app.exec();
}
