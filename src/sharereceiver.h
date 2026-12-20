#pragma once

#include <QDBusContext>
#include <QObject>
#include <QStringList>
#include <QVariantMap>

// Share target for Spotify links: the Sailfish share sheet calls share() on
// the D-Bus service <OrganizationName>.<ApplicationName> of the desktop file
// (io.github.trullof.harbour-klangfaenger) at /share/spotify, interface
// org.sailfishos.share. A link shared by the browser arrives as
// {type: "text/x-url", status: <url>, linkTitle: ...}; other apps share text.
//
// Links are queued until the main page can load them.
class ShareReceiver : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.sailfishos.share")
    Q_PROPERTY(bool hasPending READ hasPending NOTIFY pendingChanged)
    Q_PROPERTY(QString pendingUrl READ pendingUrl NOTIFY pendingChanged)

public:
    explicit ShareReceiver(QObject* parent = nullptr);

    // registers /share/spotify and the service name; true on success
    bool registerOnSessionBus();

    bool hasPending() const { return !m_pending.isEmpty(); }
    QString pendingUrl() const { return m_pending.isEmpty() ? QString() : m_pending.last(); }
    // the most recent shared link; older ones are dropped, as the page
    // shows one list at a time
    Q_INVOKABLE QString takePending();

signals:
    void pendingChanged();

public slots:
    Q_SCRIPTABLE void share(const QVariantMap& configuration);

private:
    QStringList m_pending;
};
