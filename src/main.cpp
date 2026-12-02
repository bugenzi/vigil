// Vigil — Claude Code chats beside the diff they produce.

#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QStandardPaths>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QUrl>

#include "chats.h"
#include "launcher.h"
#include "repo.h"
#include "sessions.h"
#include "theme.h"
#include "transcript.h"
#include "translator.h"
#include "voice.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("vigil");
    app.setOrganizationName("vigil");

    // The app used to be called War Room. Carry its saved settings (text
    // size, mode, message history) over once, so the rename resets nothing.
    {
        const QString config = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
        const QString now = config + "/vigil/vigil.conf";
        const QString before = config + "/warroom/warroom.conf";
        if (!QFile::exists(now) && QFile::exists(before) && QDir().mkpath(config + "/vigil"))
            QFile::copy(before, now);
    }
    app.setApplicationVersion("0.1.0");

    // Matches the window to vigil.desktop, so the compositor (Wayland
    // app_id) and the launcher pick up the installed icon.
    app.setDesktopFileName("vigil");
    app.setWindowIcon(QIcon::fromTheme("vigil"));

    QQuickStyle::setStyle("Material");

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Sessions sessions;
    Transcript transcript;
    Repo repo;
    Chats chats;
    Launcher launcher;
    Voice voice;

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    auto *context = engine.rootContext();
    context->setContextProperty("translator", &translator);
    context->setContextProperty("theme", &theme);
    context->setContextProperty("sessions", &sessions);
    context->setContextProperty("transcript", &transcript);
    context->setContextProperty("repo", &repo);
    context->setContextProperty("chat", &chats);
    context->setContextProperty("launcher", &launcher);
    context->setContextProperty("voice", &voice);
    // A folder passed on the command line opens its newest chat first.
    context->setContextProperty("startFolder", app.arguments().value(1));
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    return app.exec();
}
