// Minimal QML runner for the tests: loads one QML file, prints console output,
// exits when the QML calls Qt.exit(). The `qml` CLI is not usable for this
// (it hangs in this environment), hence this 25-line runner.
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QDir>
#include <QTimer>
#include <cstdio>

static void handler(QtMsgType, const QMessageLogContext &, const QString &m)
{
    fprintf(stdout, "%s\n", m.toUtf8().constData());
    fflush(stdout);
}

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    qInstallMessageHandler(handler);
    if (argc < 2) {
        fprintf(stderr, "usage: qml_probe <file.qml> [more.qml ...]\n");
        return 2;
    }
    QQmlApplicationEngine engine;
    for (int i = 1; i < argc; ++i) {
        QQmlComponent component(&engine, QUrl::fromLocalFile(QDir::cleanPath(argv[i])));
        if (!component.isReady()) {
            fprintf(stderr, "COMPILE FAILED %s:\n%s\n", argv[i], qPrintable(component.errorString()));
            return 1;
        }
        if (!component.create()) {
            fprintf(stderr, "CREATE FAILED %s: %s\n", argv[i], qPrintable(component.errorString()));
            return 1;
        }
    }
    int exitCode = 0;
    QObject::connect(&engine, &QQmlEngine::exit, [&](int code) {
        exitCode = code;
        QCoreApplication::quit();
    });
    QObject::connect(&engine, &QQmlApplicationEngine::quit, &QCoreApplication::quit);
    // Watchdog: a test that forgets to call Qt.exit() must not hang forever.
    QTimer::singleShot(30000, &app, &QCoreApplication::quit);
    const int rc = app.exec();
    return rc != 0 ? rc : exitCode;
}
