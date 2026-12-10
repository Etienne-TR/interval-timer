// Lanceur minimal : il donne à la fenêtre l'app_id « interval-timer » (lien
// avec le .desktop et son icône), que le runtime `qml` générique ne permet
// pas de choisir. Toute l'interface est dans main.qml.
//
// Mode développement : si INTERVAL_TIMER_QML_DIR désigne un dossier qml/
// (celui du dépôt local), main.qml est chargé depuis ce dossier et la fenêtre
// est rechargée à chaque modification d'un fichier .qml. Les sons restent
// ceux du paquet installé (ils sont créés à la construction).
#include <cstdio>

#include <QDir>
#include <QFileSystemWatcher>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QTimer>
#include <QUrl>

#include "voice.h"

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    app.setApplicationName("interval-timer");
    app.setApplicationDisplayName("Minuteur fractionné");
    app.setDesktopFileName("interval-timer");

    const QString installDir = QStringLiteral(QML_DIR);
    const QByteArray devEnv = qgetenv("INTERVAL_TIMER_QML_DIR");
    const bool dev = !devEnv.isEmpty();
    const QString qmlDir = dev ? QDir(QString::fromLocal8Bit(devEnv)).absolutePath() : installDir;

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("soundDir", QUrl::fromLocalFile(installDir).toString());
    Voice voice;
    engine.rootContext()->setContextProperty("voice", &voice);
    const QUrl mainUrl = QUrl::fromLocalFile(qmlDir + "/main.qml");

    if (!dev) {
        QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                         &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
        engine.load(mainUrl);
        return app.exec();
    }

    // ---- Rechargement à chaud ---------------------------------------------
    // On surveille le dossier (les éditeurs remplacent souvent le fichier au
    // lieu de l'écrire, ce qui ferait perdre une surveillance par fichier) et
    // on regroupe les événements rapprochés avant de recharger.
    app.setQuitOnLastWindowClosed(false);   // la fenêtre est détruite à chaque rechargement
    QFileSystemWatcher watcher;
    QTimer debounce;
    debounce.setSingleShot(true);
    debounce.setInterval(150);

    auto watchAll = [&] {
        if (!watcher.files().isEmpty())
            watcher.removePaths(watcher.files());
        QStringList files;
        for (const QString &f : QDir(qmlDir).entryList({ "*.qml", "*.js" }, QDir::Files))
            files << qmlDir + "/" + f;
        if (!files.isEmpty())
            watcher.addPaths(files);
    };

    auto reload = [&] {
        for (QObject *root : engine.rootObjects())
            root->deleteLater();
        // Laisser la destruction se faire avant de recréer la fenêtre.
        QTimer::singleShot(0, &app, [&] {
            engine.clearComponentCache();
            engine.load(mainUrl);
            std::fprintf(stderr, "interval-timer (dev) : %s rechargé\n", qPrintable(mainUrl.toLocalFile()));
            // Fenêtre fermée par l'utilisateur : on quitte vraiment.
            for (QObject *root : engine.rootObjects())
                QObject::connect(root, SIGNAL(closing(QQuickCloseEvent*)), &app, SLOT(quit()));
        });
    };

    watcher.addPath(qmlDir);
    watchAll();
    QObject::connect(&watcher, &QFileSystemWatcher::directoryChanged, &debounce, qOverload<>(&QTimer::start));
    QObject::connect(&watcher, &QFileSystemWatcher::fileChanged, &debounce, qOverload<>(&QTimer::start));
    QObject::connect(&debounce, &QTimer::timeout, &app, [&] { watchAll(); reload(); });

    std::fprintf(stderr, "interval-timer (dev) : surveillance de %s\n", qPrintable(qmlDir));
    engine.load(mainUrl);
    for (QObject *root : engine.rootObjects())
        QObject::connect(root, SIGNAL(closing(QQuickCloseEvent*)), &app, SLOT(quit()));
    return app.exec();
}
