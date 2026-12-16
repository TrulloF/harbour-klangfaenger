#include "sharereceiver.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusError>
#include <QDBusVariant>
#include <QRegularExpression>
#include <QUrl>

namespace {

const QString serviceName = QStringLiteral("io.github.trullof.harbour-klangfaenger");
const QString sharePath = QStringLiteral("/share/spotify");

// Nested values of the D-Bus call arrive as QDBusArgument or QDBusVariant
// instead of QVariantList/QVariantMap.
QVariant plain(const QVariant& value)
{
    if (value.userType() == qMetaTypeId<QDBusVariant>()) {
        return plain(value.value<QDBusVariant>().variant());
    }
    if (value.userType() != qMetaTypeId<QDBusArgument>()) {
        return value;
    }

    const QDBusArgument arg = value.value<QDBusArgument>();
    switch (arg.currentType()) {
    case QDBusArgument::ArrayType: {
        QVariantList list;
        arg.beginArray();
        while (!arg.atEnd()) {
            list << plain(arg.asVariant());
        }
        arg.endArray();
        return list;
    }
    case QDBusArgument::MapType: {
        QVariantMap map;
        arg.beginMap();
        while (!arg.atEnd()) {
            arg.beginMapEntry();
            const QString key = arg.asVariant().toString();
            map.insert(key, plain(arg.asVariant()));
            arg.endMapEntry();
        }
        arg.endMap();
        return map;
    }
    default:
        return QVariant();
    }
}

bool isSpotify(const QString& url)
{
    const QString host = QUrl(url).host().toLower();
    return host == QLatin1String("spotify.com") || host.endsWith(QLatin1String(".spotify.com"))
            || host == QLatin1String("spotify.link") || host.endsWith(QLatin1String(".spotify.link"));
}

// the first Spotify link in a shared resource: a string, or a map whose
// "status" (browser links), "data", "text" or "url" holds it
QString spotifyUrlOf(const QVariant& resource)
{
    static const QRegularExpression urlPattern(QStringLiteral("https?://[^\\s\"'<>]+"));

    QStringList texts;
    if (resource.type() == QVariant::Map) {
        const QVariantMap map = resource.toMap();
        for (const char* key : { "status", "data", "text", "url" }) {
            texts << map.value(QLatin1String(key)).toString();
        }
    } else {
        texts << resource.toString();
    }

    for (const QString& text : texts) {
        QRegularExpressionMatchIterator it = urlPattern.globalMatch(text);
        while (it.hasNext()) {
            const QString url = it.next().captured();
            if (isSpotify(url)) {
                return url;
            }
        }
    }
    return QString();
}

} // namespace

ShareReceiver::ShareReceiver(QObject* parent)
    : QObject(parent)
{
}

bool ShareReceiver::registerOnSessionBus()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    // the object first, so a share that starts the app finds it
    if (!bus.registerObject(sharePath, this, QDBusConnection::ExportScriptableSlots)) {
        qWarning("share: cannot register %s: %s", qPrintable(sharePath), qPrintable(bus.lastError().message()));
        return false;
    }
    if (!bus.registerService(serviceName)) {
        qWarning("share: cannot register %s: %s", qPrintable(serviceName), qPrintable(bus.lastError().message()));
        return false;
    }
    return true;
}

QString ShareReceiver::takePending()
{
    if (m_pending.isEmpty()) {
        return QString();
    }
    const QString url = m_pending.last();
    m_pending.clear();
    emit pendingChanged();
    return url;
}

void ShareReceiver::share(const QVariantMap& configuration)
{
    QString url;
    const QVariantList resources = plain(configuration.value(QStringLiteral("resources"))).toList();
    for (const QVariant& resource : resources) {
        url = spotifyUrlOf(plain(resource));
        if (!url.isEmpty()) {
            break;
        }
    }

    if (url.isEmpty()) {
        // the share sheet then says that this cannot be shared to Klangfaenger
        if (calledFromDBus()) {
            sendErrorReply(QDBusError::InvalidArgs, QStringLiteral("no Spotify link in the shared content"));
        }
        return;
    }

    m_pending << url;
    emit pendingChanged();
}
