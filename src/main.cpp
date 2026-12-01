// War Room — Claude Code chats beside the diff they produce.

#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QUrl>

#include "chat.h"
#include "launcher.h"
#include "repo.h"
#include "sessions.h"
#include "theme.h"
#include "transcript.h"
#include "translator.h"
#include "voice.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("warroom");
    app.setOrganizationName("warroom");
    app.setApplicationVersion("0.1.0");

    // Matches the window to warroom.desktop, so the compositor (Wayland
    // app_id) and the launcher pick up the installed icon.
    app.setDesktopFileName("warroom");
    app.setWindowIcon(QIcon::fromTheme("warroom"));

    QQuickStyle::setStyle("Material");

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Sessions sessions;
    Transcript transcript;
    Repo repo;
    Chat chat;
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
    context->setContextProperty("chat", &chat);
    context->setContextProperty("launcher", &launcher);
    context->setContextProperty("voice", &voice);
    // A folder passed on the command line opens its newest chat first.
    context->setContextProperty("startFolder", app.arguments().value(1));
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    return app.exec();
}
