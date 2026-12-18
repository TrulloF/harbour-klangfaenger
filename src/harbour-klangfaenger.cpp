#ifdef QT_QML_DEBUG
#include <QtQuick>
#endif

#include <sailfishapp.h>
#include <QGuiApplication>
#include <QQmlEngine>
#include <QQuickView>
#include <QtQml>

#include "backend.h"
#include "denoinstaller.h"
#include "filejobs.h"
#include "sharereceiver.h"

static QObject* backendProvider(QQmlEngine*, QJSEngine*)
{
    return new Backend();
}

static QObject* denoProvider(QQmlEngine*, QJSEngine*)
{
    return new DenoInstaller();
}

Q_DECL_EXPORT int main(int argc, char* argv[])
{
    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));
    qmlRegisterSingletonType<Backend>("harbour.klangfaenger", 1, 0, "Backend", backendProvider);
    qmlRegisterSingletonType<DenoInstaller>("harbour.klangfaenger", 1, 0, "Deno", denoProvider);

    FileJobs fileJobs; // declared before the view, so it outlives the QML engine
    QScopedPointer<QQuickView> view(SailfishApp::createView());
    // owned by the application, so it outlives the view and its QML
    ShareReceiver* shareReceiver = new ShareReceiver(app.data());
    view->rootContext()->setContextProperty(QStringLiteral("shareReceiver"), shareReceiver);
    view->rootContext()->setContextProperty(QStringLiteral("fileJobs"), &fileJobs);
    view->setSource(SailfishApp::pathToMainQml());
    view->show();
    // after the QML is loaded, so a share that started the app is not lost
    shareReceiver->registerOnSessionBus();
    return app->exec();
}
