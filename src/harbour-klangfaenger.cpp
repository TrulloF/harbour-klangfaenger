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

    QScopedPointer<QQuickView> view(SailfishApp::createView());
    view->setSource(SailfishApp::pathToMainQml());
    view->show();
    return app->exec();
}
