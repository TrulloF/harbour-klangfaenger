#ifdef QT_QML_DEBUG
#include <QtQuick>
#endif

#include <sailfishapp.h>
#include "appsettings.h"
#include <QGuiApplication>
#include <QQmlEngine>
#include <QQuickView>
#include <QtQml>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>

#include "backend.h"
#include "denoinstaller.h"
#include "filejobs.h"
#include "sharereceiver.h"
#include "translation.h"

static QObject* backendProvider(QQmlEngine*, QJSEngine*)
{
    return new Backend();
}

static QObject* denoProvider(QQmlEngine*, QJSEngine*)
{
    return new DenoInstaller();
}

// One-time move into our common folder layout (github/CLAUDE.md, "Folders"):
// ~/.config, ~/.local/share and ~/.cache/io.github.trullof/<app>. Only while
// the new place is still free, so a newer state is never overwritten.
static bool moveOnce(const QString& from, const QString& to)
{
    if (!QFileInfo::exists(from) || QFileInfo::exists(to))
        return false;
    QDir().mkpath(QFileInfo(to).absolutePath());
    if (!QDir().rename(from, to)) {
        qWarning("Could not move %s to %s", qPrintable(from), qPrintable(to));
        return false;
    }
    return true;
}

// A venv names its own folder in the #! lines of its scripts (bin/spotdl,
// bin/pip ...) and in pyvenv.cfg: point them to the new place.
static void fixVenv(const QString& oldVenv, const QString& newVenv)
{
    const QByteArray from = oldVenv.toUtf8();
    const QByteArray to = newVenv.toUtf8();
    QFileInfoList files = QDir(newVenv + QStringLiteral("/bin")).entryInfoList(QDir::Files | QDir::NoSymLinks);
    files << QFileInfo(newVenv + QStringLiteral("/pyvenv.cfg"));
    for (const QFileInfo& info : files) {
        if (info.size() > 1024 * 1024)
            continue;
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        QByteArray bytes = file.readAll();
        file.close();
        if (!bytes.contains(from))
            continue;
        bytes.replace(from, to);
        // WriteOnly keeps the file's mode (the scripts stay executable)
        if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate) || file.write(bytes) != bytes.size())
            qWarning("Could not update %s", qPrintable(info.filePath()));
    }
}

// up to 0.4.7: ~/.local/share|.cache/harbour-klangfaenger/harbour-klangfaenger
static void migrateFolders()
{
    const QString home = QDir::homePath();
    const QString data = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    const QString oldData = home + QStringLiteral("/.local/share/harbour-klangfaenger/harbour-klangfaenger");
    if (moveOnce(oldData, data))
        fixVenv(oldData + QStringLiteral("/venv"), data + QStringLiteral("/venv"));
    QDir().rmdir(home + QStringLiteral("/.local/share/harbour-klangfaenger"));
    moveOnce(home + QStringLiteral("/.cache/harbour-klangfaenger/harbour-klangfaenger"),
             QStandardPaths::writableLocation(QStandardPaths::CacheLocation));
    QDir().rmdir(home + QStringLiteral("/.cache/harbour-klangfaenger"));
}

Q_DECL_EXPORT int main(int argc, char* argv[])
{
    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));
    // our common folders (github/CLAUDE.md, "Folders"); unsandboxed, the app
    // got no organization of its own before (up to 0.4.7)
    app->setOrganizationName(QStringLiteral("io.github.trullof"));
    app->setApplicationName(QStringLiteral("harbour-klangfaenger"));
    installTranslation(app.data());
    migrateFolders();
    // settings file of the app, the same type in all of our dconf-free apps
    qmlRegisterType<AppSettings>("io.github.trullof", 1, 0, "AppSettings");
    qmlRegisterSingletonType<Backend>("harbour.klangfaenger", 1, 0, "Backend", backendProvider);
    qmlRegisterSingletonType<DenoInstaller>("harbour.klangfaenger", 1, 0, "Deno", denoProvider);

    FileJobs fileJobs; // declared before the view, so it outlives the QML engine
    QScopedPointer<QQuickView> view(SailfishApp::createView());
    // owned by the application, so it outlives the view and its QML
    ShareReceiver* shareReceiver = new ShareReceiver(app.data());
    view->rootContext()->setContextProperty(QStringLiteral("appVersion"), QStringLiteral(APP_VERSION));
    view->rootContext()->setContextProperty(QStringLiteral("shareReceiver"), shareReceiver);
    view->rootContext()->setContextProperty(QStringLiteral("fileJobs"), &fileJobs);
    view->setSource(SailfishApp::pathToMainQml());
    view->show();
    // after the QML is loaded, so a share that started the app is not lost
    shareReceiver->registerOnSessionBus();
    return app->exec();
}
