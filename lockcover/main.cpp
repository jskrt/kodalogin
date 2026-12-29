/*
    koda-lock: locks the screen with a crossfade.

    `koda-lock --daemon` stays running (started with the session) with everything loaded, so a
    lock starts at once; plain `koda-lock` (Meta+L) hands over to it if it's there, else locks by
    itself.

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
#include <QCoreApplication>
#include <QDBusConnectionInterface>
#include <QGuiApplication>
#include <QHash>
#include <QImage>
#include <QImageReader>
#include <QQmlEngine>
#include <QQuickImageProvider>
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
        source: "image:/" + "/koda/wallpaper"   // (split: Qt's moc reads // as a comment here)
        sourceSize: Qt.size(screenWidth, screenHeight)
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: true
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


// the wallpaper, decoded once and scaled per screen size (so a lock doesn't wait for it)
class Wallpaper : public QQuickImageProvider
{
public:
    Wallpaper()
        : QQuickImageProvider(QQuickImageProvider::Image)
    {
    }
    void preload(const QList<QScreen *> &screens)
    {
        const QUrl url = lockWallpaper();
        m_file = url.isLocalFile() ? url.toLocalFile() : url.toString();
        m_original = QImage(m_file);
        for (QScreen *screen : screens) {
            scaled(screen->size() * screen->devicePixelRatio());
        }
    }
    QImage requestImage(const QString &, QSize *size, const QSize &requested) override
    {
        const QImage image = scaled(requested);
        if (size) {
            *size = image.size();
        }
        return image;
    }

private:
    QImage scaled(const QSize &want)
    {
        if (m_original.isNull() || !want.isValid()) {
            return m_original;
        }
        const quint64 key = (quint64(want.width()) << 32) | quint32(want.height());
        if (!m_scaled.contains(key)) {
            m_scaled.insert(key, m_original.scaled(want, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation));
        }
        return m_scaled.value(key);
    }
    QString m_file;
    QImage m_original;
    QHash<quint64, QImage> m_scaled;
};

void lockNow()
{
    QDBusConnection::sessionBus().call(QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                                                                      QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("Lock")),
                                       QDBus::NoBlock);
}

const QString kService = QStringLiteral("io.github.jskrt.KodaLock");

class Locker : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "io.github.jskrt.KodaLock")
public:
    explicit Locker(bool resident)
        : m_resident(resident)
    {
        m_engine.addImageProvider(QStringLiteral("koda"), m_wallpaper = new Wallpaper);
        m_component = new QQmlComponent(&m_engine, this);
        m_component->setData(QByteArray(kQml), QUrl());
    }

    // the "show above the lock screen" protocol, on our own event queue
    bool init()
    {
        auto *native = QGuiApplication::platformNativeInterface();
        m_display = static_cast<wl_display *>(native->nativeResourceForIntegration("wl_display"));
        if (!m_display) {
            return false;
        }
        m_queue = wl_display_create_queue(m_display);
        auto *wrapped = static_cast<wl_display *>(wl_proxy_create_wrapper(m_display));
        wl_proxy_set_queue(reinterpret_cast<wl_proxy *>(wrapped), m_queue);
        wl_registry *registry = wl_display_get_registry(wrapped);
        wl_registry_add_listener(registry, &kRegistryListener, &m_overlay);
        wl_display_roundtrip_queue(m_display, m_queue);
        wl_proxy_wrapper_destroy(wrapped);
        m_wallpaper->preload(QGuiApplication::screens());
        return m_overlay.manager != nullptr;
    }

public Q_SLOTS:
    Q_SCRIPTABLE void Lock()
    {
        if (m_busy) {
            return;
        }
        m_busy = true;
        m_ready = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + QStringLiteral("/koda-lock-ready");
        QFile::remove(m_ready);
        auto *native = QGuiApplication::platformNativeInterface();
        for (QScreen *screen : QGuiApplication::screens()) {
            auto *view = new QQuickView(&m_engine, nullptr);
            view->setScreen(screen);
            view->setColor(Qt::transparent);
            view->setFlag(Qt::WindowTransparentForInput);   // never takes clicks
            view->setResizeMode(QQuickView::SizeRootObjectToView);
            auto *context = new QQmlContext(&m_engine, view);
            context->setContextProperty(QStringLiteral("screenWidth"), screen->size().width());
            context->setContextProperty(QStringLiteral("screenHeight"), screen->size().height());
            view->setContent(QUrl(), m_component, m_component->create(context));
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
                kde_lockscreen_overlay_v1_allow(m_overlay.manager, surface);
                wl_display_flush(m_display);
            }
            m_views.append(view);
        }
        // 1. the wallpaper fades in over the desktop; 2. lock, as soon as it covers it; 3. when the
        // lock screen is drawn, fade away; and never more than 3 s on screen
        call("show");
        QTimer::singleShot(150, this, [this] {
            lockNow();
            m_poll.start();
        });
        m_cap.start();
    }

private:
    void call(const char *method)
    {
        for (QQuickView *view : std::as_const(m_views)) {
            if (view->rootObject()) {
                QMetaObject::invokeMethod(view->rootObject(), method);
            }
        }
    }
    void finish()
    {
        m_poll.stop();
        m_cap.stop();
        QFile::remove(m_ready);
        call("hide");
        QTimer::singleShot(260, this, [this] {
            qDeleteAll(m_views);
            m_views.clear();
            m_busy = false;
            if (!m_resident) {
                QGuiApplication::quit();
            }
        });
    }

public:
    void setupTimers()
    {
        m_poll.setInterval(25);
        connect(&m_poll, &QTimer::timeout, this, [this] {
            if (QFile::exists(m_ready)) {
                finish();
            }
        });
        m_cap.setSingleShot(true);
        m_cap.setInterval(3000);
        connect(&m_cap, &QTimer::timeout, this, &Locker::finish);
    }

private:
    bool m_resident;
    bool m_busy = false;
    QQmlEngine m_engine;
    QQmlComponent *m_component = nullptr;
    Wallpaper *m_wallpaper = nullptr;
    wl_display *m_display = nullptr;
    wl_event_queue *m_queue = nullptr;
    Overlay m_overlay;
    QList<QQuickView *> m_views;
    QString m_ready;
    QTimer m_poll;
    QTimer m_cap;
};

int main(int argc, char **argv)
{
    bool resident = false;
    for (int i = 1; i < argc; ++i) {
        if (qstrcmp(argv[i], "--daemon") == 0) {
            resident = true;
        }
    }
    // Meta+L: the resident one (if it's running) does it at once
    if (!resident) {
        QCoreApplication core(argc, argv);
        auto bus = QDBusConnection::sessionBus();
        if (bus.interface() && bus.interface()->isServiceRegistered(kService)) {
            const QDBusMessage reply = bus.call(QDBusMessage::createMethodCall(kService, QStringLiteral("/"), kService, QStringLiteral("Lock")), QDBus::Block, 1000);
            if (reply.type() == QDBusMessage::ReplyMessage) {
                return 0;
            }
        }
    }

    QGuiApplication app(argc, argv);
    app.setDesktopFileName(QStringLiteral("io.github.jskrt.koda-lock"));
    app.setQuitOnLastWindowClosed(false);
    if (QGuiApplication::platformName() != QLatin1String("wayland")) {
        if (!resident) {
            lockNow();
        }
        return resident ? 1 : 0;
    }
    Locker locker(resident);
    locker.setupTimers();
    if (!locker.init()) {     // (no way to stay up through the lock: just lock)
        if (!resident) {
            lockNow();
        }
        return resident ? 1 : 0;
    }
    if (resident) {
        auto bus = QDBusConnection::sessionBus();
        bus.registerObject(QStringLiteral("/"), &locker, QDBusConnection::ExportScriptableSlots);
        if (!bus.registerService(kService)) {
            return 0;   // (one is running already)
        }
    } else {
        QTimer::singleShot(0, &locker, &Locker::Lock);
    }
    return app.exec();
}

#include "main.moc"
