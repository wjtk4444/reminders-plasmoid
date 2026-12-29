// The one thing QML cannot do: give the window of the list an identity of its
// own. Plasma shows the icon of plasmashell for all windows of its widgets,
// as the icon comes from the application id. Without this plugin the widget
// works all the same, just with that icon.

#include <QGuiApplication>
#include <QIcon>
#include <QQmlExtensionPlugin>
#include <QWindow>
#include <qqml.h>

class WindowIdentity : public QObject
{
    Q_OBJECT

public:
    // On Wayland Qt sends the id of the application once, inside show().
    Q_INVOKABLE void show(QWindow *window, const QString &appId, const QString &icon)
    {
        const QString previous = QGuiApplication::desktopFileName();
        QGuiApplication::setDesktopFileName(appId);
        window->setIcon(QIcon::fromTheme(icon));
        window->show();
        QGuiApplication::setDesktopFileName(previous);
    }
};

class RemindWindowPlugin : public QQmlExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)

public:
    void registerTypes(const char *uri) override
    {
        qmlRegisterType<WindowIdentity>(uri, 1, 0, "WindowIdentity");
    }
};

#include "window.moc"
