#include "backend.h"
#include <QCoreApplication>

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QLocale>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QDebug>

#include <signal.h>

namespace {

const char s_Script[] = "/usr/share/harbour-klangfaenger/backend/klangfaenger.py";
// static ffmpeg 4.4 with LAME, the build spotDL's --download-ffmpeg fetches
const char s_Mp3FfmpegUrl[] = "https://github.com/eugeneware/ffmpeg-static/releases/download/b4.4/linux-arm64";
const char s_Mp3FfmpegSha256[] = "1d339661c6c5b8a4a728f731a66203211832fd7f49bcd4768ea2dd54ad4499f6";

QProcessEnvironment processEnvironment()
{
    auto env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("LC_ALL"), QStringLiteral("en_US.UTF-8"));
    env.insert(QStringLiteral("PYTHONIOENCODING"), QStringLiteral("utf-8"));
    // the app's language for the script's own messages (LC_ALL is fixed above)
    env.insert(QStringLiteral("KLANGFAENGER_LANG"), QLocale::system().name());
    return env;
}

// spotDL starts ffmpeg and more Python processes: stop the whole tree.
void killTree(qint64 pid)
{
    if (pid <= 1) {
        return;     // not started or already gone: kill(0) would hit this app itself
    }
    QDir proc(QStringLiteral("/proc"));
    const auto entries = proc.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString& entry : entries) {
        bool ok = false;
        const qint64 child = entry.toLongLong(&ok);
        if (!ok) {
            continue;
        }
        QFile stat(QStringLiteral("/proc/%1/stat").arg(child));
        if (!stat.open(QIODevice::ReadOnly)) {
            continue;
        }
        const QByteArray line = stat.readAll();
        // pid (comm) state ppid ...: comm may contain spaces, so start after ')'
        const int close = line.lastIndexOf(')');
        const QList<QByteArray> fields = line.mid(close + 2).split(' ');
        if (fields.size() > 1 && fields.at(1).toLongLong() == pid) {
            killTree(child);
        }
    }
    ::kill(pid_t(pid), SIGTERM);
}

} // anon

Backend::Backend(QObject* parent)
    : QObject(parent)
    , m_setupStatus(NotInstalled)
    , m_setupStep(0)
    , m_upgrade(false)
{
    if (spotdlInstalled()) {
        m_setupStatus = Ready;
        readVersion();
    } else if (QFileInfo::exists(venvDir() + QStringLiteral("/bin/spotdl"))) {
        m_setupError = QCoreApplication::translate("Backend", "Python wurde mit dem System aktualisiert. spotDL muss deshalb neu eingerichtet werden.");
    }
}

Backend::~Backend()
{
    if (m_job) {
        killTree(m_job->processId());
    }
    if (m_albumsJob) {
        killTree(m_albumsJob->processId());
    }
    if (m_setupProcess) {
        killTree(m_setupProcess->processId());
    }
}

QString Backend::venvDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/venv");
}

// A virtual environment belongs to one Python version: after a system update
// to the next one its packages are not found any more.
bool Backend::spotdlInstalled() const
{
    if (!QFileInfo(venvDir() + QStringLiteral("/bin/spotdl")).isExecutable()
            || !QFileInfo(python()).isExecutable()) {
        return false;
    }
    static const QRegularExpression version(QStringLiteral("^python3\\.\\d+$"));
    const QString name = QFileInfo(QFileInfo(python()).canonicalFilePath()).fileName();
    return !version.match(name).hasMatch()
            || QFileInfo(venvDir() + QStringLiteral("/lib/") + name + QStringLiteral("/site-packages/spotdl")).isDir();
}

QString Backend::python() const
{
    return venvDir() + QStringLiteral("/bin/python");
}

QString Backend::script() const
{
    return QString::fromLatin1(s_Script);
}

QString Backend::saveFile() const
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/current.spotdl");
}

QString Backend::defaultMusicDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::MusicLocation);
}

bool Backend::fileExists(const QString& path) const
{
    return !path.isEmpty() && QFileInfo::exists(path);
}

void Backend::readVersion()
{
    QProcess process;
    process.setProcessEnvironment(processEnvironment());
    process.start(venvDir() + QStringLiteral("/bin/spotdl"), QStringList() << QStringLiteral("--version"));
    if (process.waitForFinished(30000) && process.exitCode() == 0) {
        m_spotdlVersion = QString::fromUtf8(process.readAllStandardOutput()).trimmed();
    }
    // yt-dlp's version from its package folder, without starting Python again
    m_ytdlpVersion.clear();
    const QStringList libs = QDir(venvDir() + QStringLiteral("/lib")).entryList(QStringList() << QStringLiteral("python3*"), QDir::Dirs);
    for (const QString& lib : libs) {
        const QStringList info = QDir(venvDir() + QStringLiteral("/lib/") + lib + QStringLiteral("/site-packages"))
                .entryList(QStringList() << QStringLiteral("yt_dlp-*.dist-info"), QDir::Dirs);
        if (!info.isEmpty()) {
            m_ytdlpVersion = info.first().mid(7).section(QStringLiteral(".dist-info"), 0, 0);
            m_ytdlpVersion.remove(QStringLiteral(".dev0"));
        }
    }
}

void Backend::setSetupLine(const QString& line)
{
    if (m_setupLine != line) {
        m_setupLine = line;
        emit setupLineChanged();
    }
}

// --- setup ------------------------------------------------------------------

void Backend::setup()
{
    if (m_setupProcess || m_job) {
        return;
    }
    m_upgrade = m_setupStatus == Ready && spotdlInstalled();
    m_setupStatus = Installing;
    m_setupError.clear();
    m_setupStep = m_upgrade ? 1 : 0;
    emit setupChanged();
    runSetupStep();
}

void Backend::runSetupStep()
{
    QStringList args;
    QString program;
    switch (m_setupStep) {
    case 0:
        setSetupLine(QCoreApplication::translate("Backend", "Python-Umgebung wird angelegt…"));
        program = QStringLiteral("/usr/bin/python3");
        // --clear: nothing is left of an interrupted or outdated setup
        args << QStringLiteral("-m") << QStringLiteral("venv") << QStringLiteral("--clear") << venvDir();
        break;
    case 1:
        setSetupLine(m_upgrade ? QCoreApplication::translate("Backend", "spotDL und yt-dlp werden aktualisiert…")
                               : QCoreApplication::translate("Backend", "spotDL wird installiert…"));
        program = python();
        args << QStringLiteral("-m") << QStringLiteral("pip") << QStringLiteral("install")
             << QStringLiteral("--disable-pip-version-check") << QStringLiteral("--progress-bar")
             << QStringLiteral("off");
        if (m_upgrade) {
            args << QStringLiteral("--upgrade");
        }
        // yt-dlp from its daily builds (".dev0" on PyPI): sites change often,
        // fixes arrive there first. A pre-release in the specifier allows them
        // for yt-dlp only; spotDL's own upper limit still applies.
        args << QStringLiteral("spotdl") << QStringLiteral("yt-dlp[default]>=2026.10.21.dev0");
        break;
    default:
        readVersion();
        m_setupStatus = spotdlInstalled() ? Ready : NotInstalled;
        setSetupLine(QString());
        emit setupChanged();
        return;
    }

    m_setupProcess = new QProcess(this);
    m_setupProcess->setProcessEnvironment(processEnvironment());
    m_setupProcess->setProcessChannelMode(QProcess::MergedChannels);
    connect(m_setupProcess.data(), &QProcess::readyRead, this, &Backend::onSetupOutput);
    connect(m_setupProcess.data(), static_cast<void (QProcess::*)(int, QProcess::ExitStatus)>(&QProcess::finished),
            this, &Backend::onSetupFinished);
    connect(m_setupProcess.data(), &QProcess::errorOccurred, this, [this, program](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart && m_setupProcess) {   // finished() does not come
            m_setupError = QCoreApplication::translate("Backend", "%1 lässt sich nicht starten").arg(program);
            onSetupFinished(-1, QProcess::CrashExit);
        }
    });
    m_setupProcess->start(program, args);
}

void Backend::onSetupOutput()
{
    const QStringList lines = QString::fromUtf8(m_setupProcess->readAll()).split(QLatin1Char('\n'), QString::SkipEmptyParts);
    for (const QString& line : lines) {
        qDebug() << "setup:" << line;
        const QString text = line.trimmed();
        if (text.startsWith(QLatin1String("Collecting ")) || text.startsWith(QLatin1String("Downloading "))
                || text.startsWith(QLatin1String("Installing ")) || text.startsWith(QLatin1String("Successfully "))) {
            setSetupLine(text);
        }
        if (text.startsWith(QLatin1String("ERROR"))) {
            m_setupError = text;
        }
    }
}

void Backend::onSetupFinished(int code, QProcess::ExitStatus status)
{
    QProcess* process = m_setupProcess.data();
    m_setupProcess.clear();
    process->deleteLater();

    if (status != QProcess::NormalExit || code != 0) {
        if (m_setupError.isEmpty()) {
            m_setupError = QCoreApplication::translate("Backend", "Einrichtung fehlgeschlagen (Code %1)").arg(code);
        }
        m_setupStatus = spotdlInstalled() ? Ready : NotInstalled;
        setSetupLine(QString());
        emit setupChanged();
        return;
    }
    ++m_setupStep;
    runSetupStep();
}

// --- jobs -------------------------------------------------------------------

void Backend::startJob(const QString& command, const QStringList& args)
{
    if (m_job || m_setupStatus != Ready) {
        return;
    }
    m_command = command;
    m_jobBuffer.clear();
    m_job = new QProcess(this);
    m_job->setProcessEnvironment(processEnvironment());
    m_job->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_job.data(), &QProcess::readyReadStandardOutput, this, &Backend::onJobOutput);
    connect(m_job.data(), static_cast<void (QProcess::*)(int, QProcess::ExitStatus)>(&QProcess::finished),
            this, &Backend::onJobFinished);
    connect(m_job.data(), &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart || !m_job) {
            return;                                                 // finished() follows
        }
        QVariantMap map;
        map.insert(QStringLiteral("event"), QStringLiteral("error"));
        map.insert(QStringLiteral("message"),
                   QCoreApplication::translate("Backend", "spotDL lässt sich nicht starten. Bitte in den Einstellungen neu einrichten."));
        emit event(map);
        onJobFinished(-1, QProcess::CrashExit);
    });
    QStringList all;
    all << QStringLiteral("-I") << script() << command << args;
    qDebug() << "job:" << python() << all;
    m_job->start(python(), all);
    emit busyChanged();
}

QStringList Backend::downloadArgs(const QVariantMap& options) const
{
    QStringList args;
    args << QStringLiteral("--save-file") << saveFile()
         << QStringLiteral("--dir") << options.value(QStringLiteral("dir")).toString()
         << QStringLiteral("--output") << options.value(QStringLiteral("output")).toString()
         << QStringLiteral("--format") << options.value(QStringLiteral("format")).toString();
    const QString deno = options.value(QStringLiteral("deno")).toString();
    if (!deno.isEmpty()) {
        args << QStringLiteral("--deno") << deno;
    }
    const QString ffmpeg = options.value(QStringLiteral("ffmpeg")).toString();
    if (!ffmpeg.isEmpty()) {
        args << QStringLiteral("--ffmpeg") << ffmpeg;
    }
    return args;
}

void Backend::listTracks(const QString& url)
{
    startJob(QStringLiteral("list"), QStringList() << QStringLiteral("--save-file") << saveFile()
             << QStringLiteral("--") << url.trimmed());
}

void Backend::listAlbums(const QString& artistUrl)
{
    if (m_albumsJob || m_setupStatus != Ready) {
        return;
    }
    m_albumsBuffer.clear();
    m_albumsJob = new QProcess(this);
    m_albumsJob->setProcessEnvironment(processEnvironment());
    m_albumsJob->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_albumsJob.data(), &QProcess::readyReadStandardOutput, this, &Backend::onAlbumsOutput);
    connect(m_albumsJob.data(), static_cast<void (QProcess::*)(int, QProcess::ExitStatus)>(&QProcess::finished),
            this, &Backend::onAlbumsFinished);
    connect(m_albumsJob.data(), &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart && m_albumsJob) {     // finished() does not come
            onAlbumsFinished(-1, QProcess::CrashExit);
        }
    });
    m_albumsJob->start(python(), QStringList() << QStringLiteral("-I") << script()
                       << QStringLiteral("artist") << QStringLiteral("--") << artistUrl.trimmed());
    emit albumsBusyChanged();
}

void Backend::onAlbumsOutput()
{
    emitLines(m_albumsBuffer, m_albumsJob->readAllStandardOutput(), true);
}

void Backend::onAlbumsFinished(int code, QProcess::ExitStatus status)
{
    QProcess* process = m_albumsJob.data();
    onAlbumsOutput();
    m_albumsJob.clear();
    process->deleteLater();
    emit albumsBusyChanged();
    if (status != QProcess::NormalExit || code != 0) {
        QVariantMap map;
        map.insert(QStringLiteral("event"), QStringLiteral("albumsFailed"));
        emit event(map);
    }
}

void Backend::status(const QString& dir, const QString& format)
{
    startJob(QStringLiteral("status"), QStringList() << QStringLiteral("--save-file") << saveFile()
             << QStringLiteral("--dir") << dir << QStringLiteral("--format") << format);
}

// --- MP3 encoder ----------------------------------------------------------

QString Backend::mp3Dir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/ffmpeg");
}

QString Backend::mp3Ffmpeg() const
{
    const QString path = mp3Dir() + QStringLiteral("/ffmpeg");
    return !m_mp3Reply && QFileInfo(path).isExecutable() ? path : QString();
}

void Backend::failMp3(const QString& message)
{
    qWarning() << "mp3 ffmpeg:" << message;
    m_mp3File.close();
    m_mp3File.remove();
    m_mp3Error = message;
    emit mp3Changed();
}

void Backend::installMp3()
{
    if (m_mp3Reply) {
        return;
    }
    m_mp3Error.clear();
    m_mp3Progress = 0;
    if (!QDir().mkpath(mp3Dir())) {
        failMp3(QCoreApplication::translate("Backend", "Ordner %1 kann nicht angelegt werden").arg(mp3Dir()));
        return;
    }
    m_mp3File.setFileName(mp3Dir() + QStringLiteral("/ffmpeg.part"));
    if (!m_mp3File.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        failMp3(m_mp3File.errorString());
        return;
    }
    QNetworkRequest request(QUrl(QString::fromLatin1(s_Mp3FfmpegUrl)));
    request.setRawHeader("User-Agent", "harbour-klangfaenger");
    request.setAttribute(QNetworkRequest::FollowRedirectsAttribute, true);
    m_mp3Reply = m_nam.get(request);
    connect(m_mp3Reply.data(), &QNetworkReply::readyRead, this, [this]() {
        const QByteArray bytes = m_mp3Reply->readAll();
        if (m_mp3File.write(bytes) != bytes.size()) {
            m_mp3Reply->abort();
        }
    });
    connect(m_mp3Reply.data(), &QNetworkReply::downloadProgress, this, [this](qint64 received, qint64 total) {
        if (total > 0) {
            m_mp3Progress = qreal(received) / qreal(total);
            emit mp3Changed();
        }
    });
    connect(m_mp3Reply.data(), &QNetworkReply::finished, this, &Backend::onMp3Finished);
    emit mp3Changed();
}

void Backend::onMp3Finished()
{
    QNetworkReply* reply = m_mp3Reply.data();
    m_mp3File.write(reply->readAll());
    m_mp3Reply.clear();
    reply->deleteLater();
    const bool written = m_mp3File.flush() && m_mp3File.error() == QFileDevice::NoError;
    m_mp3File.close();

    if (reply->error() == QNetworkReply::OperationCanceledError && written) {
        failMp3(QString());
        return;
    }
    if (reply->error() != QNetworkReply::NoError) {
        failMp3(reply->errorString());
        return;
    }
    if (!written) {
        failMp3(QCoreApplication::translate("Backend", "Kein Platz mehr frei"));
        return;
    }

    // it is started right below: only the file that was checked before
    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (!m_mp3File.open(QIODevice::ReadOnly) || !hash.addData(&m_mp3File)
            || hash.result().toHex() != s_Mp3FfmpegSha256) {
        failMp3(QCoreApplication::translate("Backend", "Die Prüfsumme der geladenen Datei stimmt nicht"));
        return;
    }
    m_mp3File.close();

    m_mp3File.setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    QProcess check;
    check.start(m_mp3File.fileName(), QStringList() << QStringLiteral("-hide_banner") << QStringLiteral("-encoders"));
    if (!check.waitForFinished(30000) || !check.readAllStandardOutput().contains("libmp3lame")) {
        failMp3(QCoreApplication::translate("Backend", "Das geladene ffmpeg kann kein MP3"));
        return;
    }
    const QString target = mp3Dir() + QStringLiteral("/ffmpeg");
    QFile::remove(target);
    if (!m_mp3File.rename(target)) {
        failMp3(m_mp3File.errorString());
        return;
    }
    emit mp3Changed();
}

void Backend::cancelMp3()
{
    if (m_mp3Reply) {
        m_mp3Reply->abort();
    }
}

void Backend::removeMp3()
{
    if (!m_mp3Reply) {
        QDir(mp3Dir()).removeRecursively();
        emit mp3Changed();
    }
}

void Backend::download(const QVariantMap& options, const QStringList& only)
{
    QStringList args = downloadArgs(options);
    if (!only.isEmpty()) {
        args << QStringLiteral("--only") << only;
    }
    startJob(QStringLiteral("download"), args);
}

void Backend::findCandidates(const QString& trackUrl, const QString& deno)
{
    QStringList args;
    args << QStringLiteral("--save-file") << saveFile() << QStringLiteral("--url") << trackUrl;
    if (!deno.isEmpty()) {
        args << QStringLiteral("--deno") << deno;
    }
    startJob(QStringLiteral("candidates"), args);
}

void Backend::pick(const QVariantMap& options, const QString& trackUrl, const QString& youtubeId)
{
    startJob(QStringLiteral("pick"), downloadArgs(options) << QStringLiteral("--url") << trackUrl
             << QStringLiteral("--youtube-id") << youtubeId);
}

void Backend::cancel()
{
    if (m_job) {
        killTree(m_job->processId());
    }
}

void Backend::onJobOutput()
{
    emitLines(m_jobBuffer, m_job->readAllStandardOutput(), false);
}

// Albums run beside the job: their errors become "albumsError" and their log
// lines are not shown, so they do not mix with the download on the page.
void Backend::emitLines(QByteArray& buffer, const QByteArray& data, bool albums)
{
    buffer += data;
    int newline;
    while ((newline = buffer.indexOf('\n')) >= 0) {
        const QByteArray line = buffer.left(newline);
        buffer.remove(0, newline + 1);
        const QJsonDocument doc = QJsonDocument::fromJson(line);
        if (doc.isObject()) {
            QVariantMap map = doc.object().toVariantMap();
            const QString name = map.value(QStringLiteral("event")).toString();
            if (name == QLatin1String("log")) {
                qDebug() << (albums ? "albums:" : "spotdl:") << map.value(QStringLiteral("line")).toString();
                if (albums) {
                    continue;
                }
            }
            if (albums && name == QLatin1String("error")) {
                map.insert(QStringLiteral("event"), QStringLiteral("albumsError"));
            }
            emit event(map);
        } else if (!line.trimmed().isEmpty()) {
            qDebug() << "backend:" << line;
        }
    }
}

void Backend::onJobFinished(int code, QProcess::ExitStatus status)
{
    QProcess* process = m_job.data();
    onJobOutput();
    const QByteArray errors = process->readAllStandardError();
    if (!errors.trimmed().isEmpty()) {
        qWarning() << "backend stderr:" << errors;
    }
    m_job.clear();
    process->deleteLater();
    const QString command = m_command;
    emit busyChanged();
    emit jobFinished(command, status == QProcess::NormalExit && code == 0);
}

void Backend::clearHistory()
{
    if (m_job) {
        return;
    }
    QFile::remove(saveFile());
    QDir temp(QDir::homePath() + QStringLiteral("/.config/spotdl/temp"));
    if (temp.exists()) {
        const auto files = temp.entryList(QDir::Files);
        for (const QString& name : files) {
            temp.remove(name);
        }
    }
}
