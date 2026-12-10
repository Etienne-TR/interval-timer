#include "voice.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>

Voice::Voice(QObject *parent)
    : QObject(parent)
{
    // Chemins posés par l'enveloppe du paquet (piper et la voix française).
    m_piper = qEnvironmentVariable("INTERVAL_TIMER_PIPER");
    m_model = qEnvironmentVariable("INTERVAL_TIMER_VOICE");
    m_available = !m_piper.isEmpty() && QFileInfo::exists(m_piper)
               && !m_model.isEmpty() && QFileInfo::exists(m_model);

    m_cacheDir = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
               + "/interval-timer/voice";
    if (m_available)
        QDir().mkpath(m_cacheDir);
}

QString Voice::pathFor(const QString &text) const
{
    // La voix fait partie de la clé : changer de voix ne ressert pas
    // d'anciens fichiers.
    QCryptographicHash h(QCryptographicHash::Sha1);
    h.addData(QFileInfo(m_model).fileName().toUtf8());
    h.addData("\n");
    h.addData(text.toUtf8());
    return m_cacheDir + "/" + QString::fromLatin1(h.result().toHex()) + ".wav";
}

QUrl Voice::cached(const QString &text) const
{
    if (!m_available || text.isEmpty())
        return {};
    const QString p = pathFor(text);
    return QFileInfo::exists(p) ? QUrl::fromLocalFile(p) : QUrl();
}

void Voice::prepare(const QStringList &texts)
{
    if (!m_available)
        return;
    for (const QString &t : texts) {
        if (t.isEmpty() || m_queue.contains(t) || m_busy.contains(t) || !cached(t).isEmpty())
            continue;
        m_queue.append(t);
    }
    pump();
}

void Voice::request(const QString &text)
{
    if (!m_available || text.isEmpty())
        return;
    const QUrl url = cached(text);
    if (!url.isEmpty()) {
        emit ready(text, url);
        return;
    }
    if (m_busy.contains(text))
        return;                 // ready() suivra
    m_queue.removeAll(text);
    m_queue.prepend(text);
    pump();
}

void Voice::pump()
{
    while (m_busy.size() < MaxJobs && !m_queue.isEmpty()) {
        const QString text = m_queue.takeFirst();
        const QString out = pathFor(text);
        const QString tmp = out + ".part";

        auto *proc = new QProcess(this);
        proc->setProcessChannelMode(QProcess::ForwardedErrorChannel);
        proc->setStandardOutputFile(QProcess::nullDevice());
        m_busy.insert(text, true);
        connect(proc, &QProcess::finished, this, [this, proc, text, out, tmp](int code, QProcess::ExitStatus st) {
            proc->deleteLater();
            const bool ok = st == QProcess::NormalExit && code == 0 && QFileInfo(tmp).size() > 44;
            if (ok) {
                QFile::remove(out);
                QFile::rename(tmp, out);
            } else {
                QFile::remove(tmp);
            }
            finished(text, ok);
        });
        connect(proc, &QProcess::errorOccurred, this, [this, proc, text, tmp](QProcess::ProcessError e) {
            if (e != QProcess::FailedToStart)
                return;
            proc->deleteLater();
            QFile::remove(tmp);
            finished(text, false);
        });
        proc->start(m_piper, { "--model", m_model, "--output-file", tmp });
        proc->write(text.toUtf8());
        proc->write("\n");
        proc->closeWriteChannel();
    }
}

void Voice::finished(const QString &text, bool ok)
{
    m_busy.remove(text);
    if (ok)
        emit ready(text, QUrl::fromLocalFile(pathFor(text)));
    else
        qWarning("interval-timer : synthèse vocale en échec pour « %s »", qPrintable(text));
    pump();
}
