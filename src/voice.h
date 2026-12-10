#pragma once

// Annonces vocales hors ligne avec Piper.
//
// Chaque phrase est synthétisée une fois par un processus `piper`, puis
// gardée dans ~/.cache/interval-timer/voice/ (nom = empreinte de la voix et
// du texte). L'interface prépare à l'avance les phrases d'une séance pour
// que l'annonce parte sans délai au changement d'étape ; une phrase pas
// encore prête est synthétisée à la demande et signalée par ready().
#include <QHash>
#include <QObject>
#include <QStringList>
#include <QUrl>

class Voice : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)

public:
    explicit Voice(QObject *parent = nullptr);

    bool available() const { return m_available; }

    // Fichier déjà synthétisé pour ce texte, ou URL vide.
    Q_INVOKABLE QUrl cached(const QString &text) const;
    // Met en file les textes pas encore synthétisés (arrière-plan).
    Q_INVOKABLE void prepare(const QStringList &texts);
    // Synthétise ce texte en priorité ; ready() suit (tout de suite s'il est
    // déjà en cache).
    Q_INVOKABLE void request(const QString &text);

signals:
    void ready(const QString &text, const QUrl &url);

private:
    QString pathFor(const QString &text) const;
    void pump();
    void finished(const QString &text, bool ok);

    bool m_available = false;
    QString m_piper;
    QString m_model;
    QString m_cacheDir;
    QStringList m_queue;          // textes en attente, le premier d'abord
    QHash<QString, bool> m_busy;  // textes en cours de synthèse
    static constexpr int MaxJobs = 2;
};
