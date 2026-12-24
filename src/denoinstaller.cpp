#include "denoinstaller.h"
#include <QCoreApplication>

#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QStandardPaths>
#include <QSysInfo>
#include <QDebug>

#include <cstdio>

namespace {

const char s_ReleaseUrl[] = "https://api.github.com/repos/denoland/deno/releases/latest";
const char s_AssetName[] = "deno-aarch64-unknown-linux-gnu.zip";

QNetworkRequest makeRequest(const QUrl& url)
{
    QNetworkRequest request(url);
    request.setRawHeader("User-Agent", "harbour-klangfaenger");
    request.setAttribute(QNetworkRequest::FollowRedirectsAttribute, true);
    return request;
}

} // anon

DenoInstaller::DenoInstaller(QObject* parent)
    : QObject(parent)
    , m_status(StatusUnavailable)
    , m_progress(0)
    , m_installAfterRelease(false)
{
    readInstalled();
}

bool DenoInstaller::supported() const
{
    return QSysInfo::currentCpuArchitecture() == QLatin1String("arm64");
}

QString DenoInstaller::dir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/deno");
}

QString DenoInstaller::path() const
{
    return m_status == StatusReady ? dir() + QStringLiteral("/deno") : QString();
}

QString DenoInstaller::sharedPath() const
{
    // Filmfaenger's copy, if that app downloaded one: its AppDataLocation
    // since 0.3.5, before that ~/.local/share/harbour-filmfaenger/harbour-filmfaenger
    // (until Filmfaenger has started once after its update)
    for (const QString& dir : { QStringLiteral("/.local/share/io.github.trullof/harbour-filmfaenger"),
                                QStringLiteral("/.local/share/harbour-filmfaenger/harbour-filmfaenger") }) {
        const QString shared = QDir::homePath() + dir + QStringLiteral("/deno/deno");
        if (QFileInfo(shared).isExecutable())
            return shared;
    }
    return QString();
}

QString DenoInstaller::effectivePath() const
{
    const QString own = path();
    return own.isEmpty() ? sharedPath() : own;
}

QString DenoInstaller::zipPath() const
{
    return dir() + QStringLiteral("/deno.zip");
}

QString DenoInstaller::newDir() const
{
    return dir() + QStringLiteral("/new");
}

QString DenoInstaller::versionFilePath() const
{
    return dir() + QStringLiteral("/version");
}

bool DenoInstaller::updateAvailable() const
{
    return m_status == StatusReady && !m_latestVersion.isEmpty() && m_latestVersion != m_version;
}

void DenoInstaller::readInstalled()
{
    QFile versionFile(versionFilePath());
    QFileInfo binary(dir() + QStringLiteral("/deno"));
    if (binary.isExecutable() && versionFile.open(QIODevice::ReadOnly)) {
        m_version = QString::fromUtf8(versionFile.readAll()).trimmed();
        setStatus(StatusReady);
    } else {
        m_version.clear();
        setStatus(StatusUnavailable);
    }
}

void DenoInstaller::setStatus(Status value)
{
    if (m_status != value) {
        m_status = value;
    }
    emit statusChanged();
}

void DenoInstaller::setError(const QString& value)
{
    if (m_error != value) {
        m_error = value;
        emit errorChanged();
    }
}

void DenoInstaller::fail(const QString& message)
{
    qWarning() << "Deno:" << message;
    m_zip.close();
    QFile::remove(zipPath());
    QDir(newDir()).removeRecursively();
    setError(message);
    readInstalled();
}

void DenoInstaller::requestRelease(bool install)
{
    m_installAfterRelease = install;
    m_reply = m_nam.get(makeRequest(QUrl(QString::fromLatin1(s_ReleaseUrl))));
    connect(m_reply.data(), &QNetworkReply::finished, this, &DenoInstaller::onReleaseFinished);
}

void DenoInstaller::checkForUpdate()
{
    if (!supported() || m_reply || m_status != StatusReady) {
        return;
    }
    requestRelease(false);
}

void DenoInstaller::download()
{
    if (!supported()) {
        setError(QStringLiteral("Deno is only available for aarch64"));
        return;
    }
    if (m_reply || m_extract) {
        return;
    }
    setError(QString());
    m_progress = 0;
    emit progressChanged();
    setStatus(StatusDownloading);
    requestRelease(true);
}

void DenoInstaller::onReleaseFinished()
{
    QNetworkReply* reply = m_reply.data();
    m_reply.clear();
    reply->deleteLater();

    if (reply->error() != QNetworkReply::NoError) {
        if (m_installAfterRelease) {
            fail(reply->errorString());
        }
        return;
    }

    const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
    const QString tag = root.value(QStringLiteral("tag_name")).toString();
    if (tag.isEmpty()) {
        if (m_installAfterRelease) {
            fail(QStringLiteral("No Deno release found"));
        }
        return;
    }

    m_latestVersion = tag;
    emit latestVersionChanged();

    if (!m_installAfterRelease) {
        return;
    }

    if (!QDir().mkpath(dir())) {
        fail(QStringLiteral("Cannot create %1").arg(dir()));
        return;
    }

    m_zip.setFileName(zipPath());
    if (!m_zip.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        fail(m_zip.errorString());
        return;
    }

    // GitHub gives the checksum of every file of a release
    m_sha256.clear();
    const QJsonArray assets = root.value(QStringLiteral("assets")).toArray();
    for (const auto& value : assets) {
        const QJsonObject asset = value.toObject();
        const QString digest = asset.value(QStringLiteral("digest")).toString();
        if (asset.value(QStringLiteral("name")).toString() == QLatin1String(s_AssetName)
                && digest.startsWith(QLatin1String("sha256:"))) {
            m_sha256 = digest.mid(7).toLower().toLatin1();
        }
    }
    if (m_sha256.size() != 64) {
        fail(QCoreApplication::translate("DenoInstaller", "GitHub nennt keine Prüfsumme für Deno"));
        return;
    }

    m_installingVersion = tag;
    const QUrl url(QStringLiteral("https://github.com/denoland/deno/releases/download/%1/%2")
                   .arg(tag, QString::fromLatin1(s_AssetName)));
    m_reply = m_nam.get(makeRequest(url));
    connect(m_reply.data(), &QNetworkReply::readyRead, this, &DenoInstaller::onZipReadyRead);
    connect(m_reply.data(), &QNetworkReply::downloadProgress, this, &DenoInstaller::onZipProgress);
    connect(m_reply.data(), &QNetworkReply::finished, this, &DenoInstaller::onZipFinished);
}

void DenoInstaller::onZipReadyRead()
{
    if (m_reply && m_zip.isOpen()) {
        const QByteArray bytes = m_reply->readAll();
        if (m_zip.write(bytes) != bytes.size()) {
            m_reply->abort();
        }
    }
}

void DenoInstaller::onZipProgress(qint64 received, qint64 total)
{
    if (total > 0) {
        m_progress = qreal(received) / qreal(total);
        emit progressChanged();
    }
}

void DenoInstaller::onZipFinished()
{
    QNetworkReply* reply = m_reply.data();
    m_reply.clear();
    reply->deleteLater();

    onZipReadyRead();
    const bool writeOk = m_zip.flush() && m_zip.error() == QFileDevice::NoError;
    m_zip.close();

    if (reply->error() == QNetworkReply::OperationCanceledError) {
        fail(writeOk ? QString() : QStringLiteral("No space left on device"));
        return;
    }
    if (reply->error() != QNetworkReply::NoError) {
        fail(reply->errorString());
        return;
    }
    if (!writeOk) {
        fail(QStringLiteral("No space left on device"));
        return;
    }

    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (!m_zip.open(QIODevice::ReadOnly) || !hash.addData(&m_zip) || hash.result().toHex() != m_sha256) {
        fail(QCoreApplication::translate("DenoInstaller", "Die Prüfsumme der geladenen Datei stimmt nicht"));
        return;
    }
    m_zip.close();

    // Extract with Python's zipfile module: python3 is required for
    // yt-dlp anyway, and there is no unzip on a stock Sailfish OS.
    // The installed version stays until the new one is complete.
    setStatus(StatusInstalling);
    QDir(newDir()).removeRecursively();
    m_extract = new QProcess(this);
    connect(m_extract.data(), static_cast<void (QProcess::*)(int, QProcess::ExitStatus)>(&QProcess::finished),
            this, &DenoInstaller::onExtractFinished);
    connect(m_extract.data(), &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart || !m_extract) {
            return;                     // finished() follows
        }
        m_extract->deleteLater();
        m_extract.clear();
        fail(QCoreApplication::translate("DenoInstaller", "python3 lässt sich nicht starten"));
    });
    m_extract->start(QStringLiteral("/usr/bin/python3"),
                     QStringList() << QStringLiteral("-m") << QStringLiteral("zipfile")
                                   << QStringLiteral("-e") << zipPath() << newDir());
}

void DenoInstaller::onExtractFinished()
{
    QProcess* process = m_extract.data();
    m_extract.clear();
    process->deleteLater();
    QFile::remove(zipPath());

    const QString binary = newDir() + QStringLiteral("/deno");
    if (process->exitStatus() != QProcess::NormalExit || process->exitCode() != 0
            || !QFileInfo::exists(binary)) {
        fail(QStringLiteral("Extracting Deno failed: %1")
             .arg(QString::fromUtf8(process->readAllStandardError()).trimmed()));
        return;
    }

    QFile(binary).setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner
                                 | QFile::ReadGroup | QFile::ExeGroup
                                 | QFile::ReadOther | QFile::ExeOther);
    // rename() replaces the old file in one step
    if (::rename(QFile::encodeName(binary).constData(),
                 QFile::encodeName(dir() + QStringLiteral("/deno")).constData()) != 0) {
        fail(QStringLiteral("Cannot replace %1").arg(dir() + QStringLiteral("/deno")));
        return;
    }
    QDir(newDir()).removeRecursively();

    QFile versionFile(versionFilePath());
    if (!versionFile.open(QIODevice::WriteOnly | QIODevice::Truncate)
            || versionFile.write(m_installingVersion.toUtf8()) < 0) {
        fail(versionFile.errorString());
        return;
    }
    versionFile.close();

    setError(QString());
    readInstalled();
    emit latestVersionChanged();
}

void DenoInstaller::cancel()
{
    if (m_reply) {
        m_reply->abort();
    }
}

void DenoInstaller::remove()
{
    if (m_reply || m_extract) {
        return;
    }
    QDir(dir()).removeRecursively();
    setError(QString());
    readInstalled();
}
