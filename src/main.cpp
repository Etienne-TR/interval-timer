// Lanceur minimal : il ne sert qu'à donner à la fenêtre l'app_id
// « interval-timer » (lien avec le .desktop et son icône), que le runtime
// `qml` générique ne permet pas de choisir. Toute l'interface est dans
// main.qml, chargé depuis le dossier d'installation.
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QUrl>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    app.setApplicationName("interval-timer");
    app.setApplicationDisplayName("Minuteur fractionné");
    app.setDesktopFileName("interval-timer");

    QQmlApplicationEngine engine;
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                     &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);

    const QByteArray dir = qgetenv("INTERVAL_TIMER_QML_DIR");
    const QString qmlDir = dir.isEmpty() ? QStringLiteral(QML_DIR) : QString::fromLocal8Bit(dir);
    engine.load(QUrl::fromLocalFile(qmlDir + "/main.qml"));

    return app.exec();
}
