#pragma once

#include <QFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QStringList>
#include <QVariantMap>

// Sets up spotDL in a Python virtual environment (AppDataLocation/venv) and
// runs backend/klangfaenger.py, which reports through JSON lines.
class Backend : public QObject
{
    Q_OBJECT
    Q_PROPERTY(SetupStatus setupStatus READ setupStatus NOTIFY setupChanged)
    Q_PROPERTY(QString spotdlVersion READ spotdlVersion NOTIFY setupChanged)
    Q_PROPERTY(QString ytdlpVersion READ ytdlpVersion NOTIFY setupChanged)
    Q_PROPERTY(QString setupLine READ setupLine NOTIFY setupLineChanged)
    Q_PROPERTY(QString setupError READ setupError NOTIFY setupChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString command READ command NOTIFY busyChanged)
    // the albums of an artist come from their own process, so they can be
    // looked at while a download runs
    Q_PROPERTY(bool albumsBusy READ albumsBusy NOTIFY albumsBusyChanged)
    Q_PROPERTY(QString saveFile READ saveFile CONSTANT)
    Q_PROPERTY(QString defaultMusicDir READ defaultMusicDir CONSTANT)
    // MP3 needs an ffmpeg with LAME: the static build spotDL also uses
    Q_PROPERTY(QString mp3Ffmpeg READ mp3Ffmpeg NOTIFY mp3Changed)
    Q_PROPERTY(bool mp3Downloading READ mp3Downloading NOTIFY mp3Changed)
    Q_PROPERTY(qreal mp3Progress READ mp3Progress NOTIFY mp3Changed)
    Q_PROPERTY(QString mp3Error READ mp3Error NOTIFY mp3Changed)

public:
    enum SetupStatus {
        NotInstalled,
        Installing,
        Ready,
    };
    Q_ENUM(SetupStatus)

    explicit Backend(QObject* parent = nullptr);
    ~Backend();

    SetupStatus setupStatus() const { return m_setupStatus; }
    QString spotdlVersion() const { return m_spotdlVersion; }
    QString ytdlpVersion() const { return m_ytdlpVersion; }
    QString setupLine() const { return m_setupLine; }
    QString setupError() const { return m_setupError; }
    bool busy() const { return m_job; }
    QString command() const { return m_command; }
    bool albumsBusy() const { return m_albumsJob; }
    QString saveFile() const;
    QString defaultMusicDir() const;
    QString mp3Ffmpeg() const;
    bool mp3Downloading() const { return m_mp3Reply; }
    qreal mp3Progress() const { return m_mp3Progress; }
    QString mp3Error() const { return m_mp3Error; }

    // install, or update when already installed
    Q_INVOKABLE void setup();
    Q_INVOKABLE void listTracks(const QString& url);
    Q_INVOKABLE void listAlbums(const QString& artistUrl);
    Q_INVOKABLE void status(const QString& dir, const QString& format);
    Q_INVOKABLE void installMp3();
    Q_INVOKABLE void cancelMp3();
    Q_INVOKABLE void removeMp3();
    Q_INVOKABLE void download(const QVariantMap& options, const QStringList& only);
    Q_INVOKABLE void findCandidates(const QString& trackUrl, const QString& deno);
    Q_INVOKABLE void pick(const QVariantMap& options, const QString& trackUrl, const QString& youtubeId);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE bool fileExists(const QString& path) const;
    // forgets the last track list and spotDL's temporary files
    Q_INVOKABLE void clearHistory();

signals:
    void setupChanged();
    void setupLineChanged();
    void busyChanged();
    void albumsBusyChanged();
    void event(const QVariantMap& event);
    void jobFinished(const QString& command, bool ok);
    void mp3Changed();

private slots:
    void onSetupOutput();
    void onSetupFinished(int code, QProcess::ExitStatus status);
    void onJobOutput();
    void onJobFinished(int code, QProcess::ExitStatus status);
    void onAlbumsOutput();
    void onAlbumsFinished(int code, QProcess::ExitStatus status);
    void onMp3Finished();

private:
    QString venvDir() const;
    QString python() const;
    bool spotdlInstalled() const;
    QString script() const;
    void readVersion();
    void runSetupStep();
    void startJob(const QString& command, const QStringList& args);
    void emitLines(QByteArray& buffer, const QByteArray& data, bool albums);
    QStringList downloadArgs(const QVariantMap& options) const;
    void setSetupLine(const QString& line);

    QString mp3Dir() const;
    void failMp3(const QString& message);

    QNetworkAccessManager m_nam;
    QPointer<QNetworkReply> m_mp3Reply;
    QFile m_mp3File;
    qreal m_mp3Progress = 0;
    QString m_mp3Error;
    QPointer<QProcess> m_setupProcess;
    QPointer<QProcess> m_job;
    QByteArray m_jobBuffer;
    QPointer<QProcess> m_albumsJob;
    QByteArray m_albumsBuffer;
    QString m_command;
    SetupStatus m_setupStatus;
    QString m_spotdlVersion;
    QString m_ytdlpVersion;
    QString m_setupLine;
    QString m_setupError;
    int m_setupStep;
    bool m_upgrade;
};
