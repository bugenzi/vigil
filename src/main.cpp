// Vigil — Claude Code chats beside the diff they produce.

#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QStandardPaths>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>

#include "chatlist.h"
#include "ink.h"
#include "chats.h"
#include "launcher.h"
#include "repo.h"
#include "sessions.h"
#include "steering.h"
#include "projectmap.h"
#include "theme.h"
#include "transcript.h"
#include "translator.h"
#include "usage.h"
#include "voice.h"

int main(int argc, char *argv[]) {
    // Run by Claude Code before each tool call once steering is on (see
    // Steering). Answers before any window or GUI starts, so it is quick.
    if (argc > 1 && qstrcmp(argv[1], "--steer-hook") == 0) {
        QFile in;
        if (!in.open(stdin, QIODevice::ReadOnly))
            return 0;
        QString reason;
        const int code = Steering::runHook(in.readAll(), Steering::defaultNoteDir(), &reason);
        if (code != 0)
            fprintf(stderr, "%s\n", reason.toUtf8().constData());
        return code;
    }
    // Run by Claude Code when it asks to run something: waits a little for
    // your Allow or Deny on a board card, else the terminal asks.
    if (argc > 1 && qstrcmp(argv[1], "--permission-hook") == 0) {
        QFile in;
        if (!in.open(stdin, QIODevice::ReadOnly))
            return 0;
        const QByteArray out = Steering::runPermissionHook(in.readAll(), Steering::defaultStateDir());
        if (!out.isEmpty())
            fprintf(stdout, "%s\n", out.constData());
        return 0;
    }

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
    app.setApplicationVersion("0.2.0");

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
    // For README pictures: VIGIL_DEMO_DIR points at a made-up ~/.claude
    // (projects/, sessions/) so screenshots never show real chats.
    const QString demo = qEnvironmentVariable("VIGIL_DEMO_DIR");
    Sessions sessions(demo.isEmpty() ? QString() : demo + "/projects", nullptr,
                      demo.isEmpty() ? QString() : demo + "/sessions",
                      demo.isEmpty() ? QString() : demo + "/seen.json");
    Transcript transcript;
    Repo repo;
    Chats chats;
    // Never a second copy of a chat that is open in a terminal (issue #14).
    chats.setLiveCheck([&sessions](const QString &id) { return sessions.openInTerminal(id); });
    Launcher launcher;
    Voice voice;
    // Demo screenshots never touch the real settings or state folder: they
    // use settings.json and state/ inside the demo folder.
    Steering steering(nullptr, demo.isEmpty() ? QString() : demo + "/settings.json",
                      demo.isEmpty() ? QString() : demo + "/state/steer");
    steering.startHeartbeat();
    ProjectMap projectMap;
    ChatList chatList;
    Ink ink;
    // What you used, read from the same logs (the demo folder in screenshots).
    Usage usage(demo.isEmpty() ? QString() : demo + "/projects");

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
    context->setContextProperty("steering", &steering);
    context->setContextProperty("projectMap", &projectMap);
    context->setContextProperty("chatList", &chatList);
    context->setContextProperty("usage", &usage);
    context->setContextProperty("ink", &ink);
    // A folder passed on the command line opens its newest chat first.
    context->setContextProperty("startFolder", app.arguments().value(1));
    context->setContextProperty("devShowImage", qEnvironmentVariableIntValue("VIGIL_SHOW_IMAGE"));
    // For screenshots: VIGIL_OPEN=fleet, map or chat:<id> opens that view on start.
    context->setContextProperty("devOpen", qEnvironmentVariable("VIGIL_OPEN"));
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    // For README pictures and design checks: VIGIL_SCREENSHOT=out.png saves
    // the window after VIGIL_SCREENSHOT_DELAY ms (default 2500) and quits.
    // For screenshots: VIGIL_WINDOW=1280x1200 sizes the window.
    const QStringList size = qEnvironmentVariable("VIGIL_WINDOW").split('x');
    if (size.size() == 2)
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first()))
            window->resize(size[0].toInt(), size[1].toInt());
    const QString shot = qEnvironmentVariable("VIGIL_SCREENSHOT");
    if (!shot.isEmpty()) {
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        const int delay = qEnvironmentVariableIntValue("VIGIL_SCREENSHOT_DELAY");
        QTimer::singleShot(delay > 0 ? delay : 2500, &app, [window, shot] {
            if (window)
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
