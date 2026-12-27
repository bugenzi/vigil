#pragma once

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QElapsedTimer>
#include <QSignalSpy>
#include <QThread>
#include <thread>

#include <QBuffer>
#include <QImage>

#include "activity.h"
#include "images.h"
#include "projectmap.h"

#include <QProcess>
#include <cmath>
#include "transcript.h"
#include "launcher.h"
#include "sessions.h"
#include "steering.h"

// What each chat is doing (working, waiting for you, done), what Claude
// said last, and which chats you haven't read yet.
class ActivityTests : public QObject {
    Q_OBJECT

private slots:
    void finishedTurnIsDone() {
        const auto t = Activity::parse(said("All set. **Tests pass.**", "end_turn"));
        QCOMPARE(t.last, QString("end_turn"));
        QCOMPARE(Activity::guess(t, 5), QString("done"));
        QCOMPARE(Activity::guess(t, 99999), QString("done"));
        // Markdown marks are left out of the one-line summary.
        QCOMPARE(t.said, QString("All set. Tests pass."));
    }

    void unansweredToolWaitsForYou() {
        const auto t = Activity::parse(tool("t1", "Bash", R"({"command":"rm -rf build"})"));
        // Fresh: it may just be running. After a while: a permission prompt.
        QCOMPARE(Activity::guess(t, 5), QString("working"));
        QCOMPARE(Activity::guess(t, 60), QString("waiting"));
        QCOMPARE(t.doing, QString("Running rm -rf build"));
    }

    void modesThatNeverAskKeepWorking() {
        const QByteArray bypass = mode("bypassPermissions") + tool("t1", "Bash", R"({"command":"make"})");
        QCOMPARE(Activity::guess(Activity::parse(bypass), 60), QString("working"));

        const QByteArray edits = mode("acceptEdits") + tool("t1", "Edit", R"({"file_path":"/w/src/app.ts"})");
        const auto t = Activity::parse(edits);
        QCOMPARE(Activity::guess(t, 60), QString("working"));
        QCOMPARE(t.doing, QString("Editing app.ts"));

        // An edit is fine in Accept edits, but a command still asks.
        const QByteArray mixed = mode("acceptEdits") + tool("t1", "Bash", R"({"command":"make"})");
        QCOMPARE(Activity::guess(Activity::parse(mixed), 60), QString("waiting"));
    }

    void answeredToolIsNotTheCurrentStep() {
        const QByteArray log = tool("t1", "Read", R"({"file_path":"/w/README.md"})") + result("t1");
        const auto t = Activity::parse(log);
        QCOMPARE(t.last, QString("user"));
        QCOMPARE(t.doing, QString());
        QCOMPARE(Activity::guess(t, 10), QString("working"));
        QCOMPARE(Activity::guess(t, 600), QString("idle"));
    }

    void interruptedIsIdle() {
        const QByteArray log = prompt("Fix it") + prompt("[Request interrupted by user]");
        const auto t = Activity::parse(log);
        QCOMPARE(Activity::guess(t, 1), QString("idle"));
        // The interruption isn't something you asked.
        QCOMPARE(t.asked, QString("Fix it"));
    }

    void askedSkipsRemindersAndCommands() {
        const QByteArray log = prompt("<system-reminder>x</system-reminder>Make the list calmer")
                               + prompt("<command-name>/clear</command-name>")
                               + said("Done.", "end_turn");
        const auto t = Activity::parse(log);
        QCOMPARE(t.asked, QString("Make the list calmer"));
        QCOMPARE(t.said, QString("Done."));
    }

    void sidechainChatterIsLeftOut() {
        QByteArray log = said("Main reply.", "end_turn");
        log += R"({"type":"assistant","isSidechain":true,"message":{"stop_reason":"tool_use","content":[{"type":"text","text":"helper"}]}})" "\n";
        const auto t = Activity::parse(log);
        QCOMPARE(t.said, QString("Main reply."));
        QCOMPARE(Activity::guess(t, 1), QString("done"));
    }

    void runningProcessHasTheLastWord() {
        Activity::Live busy{"busy", ""}, waiting{"waiting", "permission"}, idle{"idle", ""};
        QCOMPARE(Activity::settle("idle", &busy, true), QString("working"));
        QCOMPARE(Activity::settle("working", &waiting, true), QString("waiting"));
        // At its prompt, or no process at all: nothing is running.
        QCOMPARE(Activity::settle("working", &idle, true), QString("idle"));
        QCOMPARE(Activity::settle("waiting", nullptr, true), QString("idle"));
        QCOMPARE(Activity::settle("done", nullptr, true), QString("done"));
        // No records at all (older Claude Code): the guess stands.
        QCOMPARE(Activity::settle("waiting", nullptr, false), QString("waiting"));
    }

    void oneLineCutsLongText() {
        QCOMPARE(Activity::oneLine("a\n\n  b   c", 80), QString("a b c"));
        QCOMPARE(Activity::oneLine(QString(100, 'x'), 10), QString(9, 'x') + QString("…"));
    }

    void sessionsSayWhatNeedsYou() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("projects/-w-demo");
        const QString seen = dir.path() + "/seen.json";
        // Seen file from an earlier run, so the chat below is new.
        write(seen, R"({"since":0,"chats":{}})");
        write(dir.path() + "/projects/-w-demo/s1.jsonl", prompt("Fix the bug") + said("Fixed. Want me to add a test?", "end_turn"));
        write(dir.path() + "/projects/-w-demo/s2.jsonl", prompt("Long job") + tool("t9", "Edit", R"({"file_path":"/w/x.cpp"})"));

        Sessions s(dir.path() + "/projects", nullptr, dir.path() + "/no-live-records", seen);
        const QVariantMap done = s.find("s1");
        QCOMPARE(done.value("state").toString(), QString("done"));
        QCOMPARE(done.value("said").toString(), QString("Fixed. Want me to add a test?"));
        QCOMPARE(done.value("asked").toString(), QString("Fix the bug"));
        QVERIFY(done.value("unread").toBool());
        QVERIFY(done.value("needsYou").toBool());

        const QVariantMap busy = s.find("s2");
        QCOMPARE(busy.value("state").toString(), QString("working"));
        QCOMPARE(busy.value("doing").toString(), QString("Editing x.cpp"));
        QVERIFY(!busy.value("needsYou").toBool());
        QCOMPARE(s.needsYouCount(), 1);
        QCOMPARE(s.workingCount(), 1);

        // Looking at it marks it read, and that is remembered.
        QSignalSpy changed(&s, &Sessions::changed);
        s.markSeen("s1");
        QCOMPARE(changed.count(), 1);
        QVERIFY(!s.find("s1").value("unread").toBool());
        QCOMPARE(s.needsYouCount(), 0);
        Sessions again(dir.path() + "/projects", nullptr, dir.path() + "/no-live-records", seen);
        QVERIFY(!again.find("s1").value("unread").toBool());

        // A new reply after that is unread again.
        QFile log(dir.path() + "/projects/-w-demo/s1.jsonl");
        QVERIFY(log.open(QIODevice::Append));
        log.write(prompt("Yes") + said("Added.", "end_turn"));
        log.close();
        QVERIFY(log.open(QIODevice::ReadWrite));
        QVERIFY(log.setFileTime(QDateTime::currentDateTime().addSecs(5), QFileDevice::FileModificationTime));
        log.close();
        again.refresh();
        QVERIFY(again.find("s1").value("unread").toBool());
        QCOMPARE(again.find("s1").value("said").toString(), QString("Added."));
    }

    void firstRunStartsCalm() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("projects/-w-demo");
        write(dir.path() + "/projects/-w-demo/s1.jsonl", said("Old news.", "end_turn"));
        QFile f(dir.path() + "/projects/-w-demo/s1.jsonl");
        QVERIFY(f.open(QIODevice::ReadWrite));
        QVERIFY(f.setFileTime(QDateTime::currentDateTime().addSecs(-60), QFileDevice::FileModificationTime));
        f.close();
        // No seen file yet: what finished before Vigil ran counts as read.
        Sessions s(dir.path() + "/projects", nullptr, dir.path() + "/none", dir.path() + "/state/seen.json");
        QCOMPARE(s.find("s1").value("state").toString(), QString("done"));
        QVERIFY(!s.find("s1").value("unread").toBool());
        QVERIFY(QFile::exists(dir.path() + "/state/seen.json"));
    }

    void recentStepsAreInOrder() {
        QByteArray log;
        for (int i = 1; i <= 8; ++i)
            log += tool("t" + QByteArray::number(i), "Read", R"({"file_path":"/w/f)" + QByteArray::number(i) + R"(.txt"})")
                   + result("t" + QByteArray::number(i));
        log += tool("t9", "Bash", R"({"command":"make test"})");
        const auto t = Activity::parse(log);
        // The last six, oldest first, each with its id.
        QCOMPARE(t.recent.size(), 6);
        QCOMPARE(t.recent.first(), QString("t4\tReading f4.txt"));
        QCOMPARE(t.recent.last(), QString("t9\tRunning make test"));
        QCOMPARE(t.recentTools.size(), 6);
        QCOMPARE(t.recentTools.last(), QString("Bash"));
    }

    void terminalWindowIsFoundUpTheProcessTree() {
        // claude (300) runs in a shell (200) in a terminal window (100).
        const QHash<qint64, qint64> parent{{300, 200}, {200, 100}, {100, 1}};
        const auto parentOf = [&](qint64 p) { return parent.value(p); };
        QCOMPARE(Launcher::windowOwner(300, {100, 999}, parentOf), qint64(100));
        // In tmux the chain never reaches a window.
        QCOMPARE(Launcher::windowOwner(300, {999}, parentOf), qint64(0));
        QCOMPARE(Launcher::windowOwner(0, {100}, parentOf), qint64(0));
    }

    // ---- Issue #14: a chat open in a terminal is never resumed a second time.

    void vigilsOwnClaudeIsToldApartByItsParents() {
        // Vigil (50) runs claude -p through a shim (60 -> 70). A terminal
        // claude (300) runs under a shell (200) and a window (100).
        const QHash<qint64, qint64> parent{{70, 60}, {60, 50}, {50, 1}, {300, 200}, {200, 100}, {100, 1}};
        const auto parentOf = [&](qint64 p) { return parent.value(p); };
        QVERIFY(Activity::runsUnder(70, 50, parentOf));
        QVERIFY(Activity::runsUnder(60, 50, parentOf));
        QVERIFY(!Activity::runsUnder(300, 50, parentOf));
        QVERIFY(!Activity::runsUnder(0, 50, parentOf));
        QVERIFY(!Activity::runsUnder(70, 0, parentOf));
        // The real tree: this test runs under its own parent.
        const qint64 self = QCoreApplication::applicationPid();
        QCOMPARE(Activity::parentPid(self) > 0, true);
        QVERIFY(Activity::runsUnder(self, Activity::parentPid(self), Activity::parentPid));
        QVERIFY(!Activity::runsUnder(1, self, Activity::parentPid));
    }

    void aChatOpenInATerminalIsLiveElsewhere() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("projects/-w-demo");
        QDir(dir.path()).mkpath("sessions");
        write(dir.path() + "/projects/-w-demo/term.jsonl",
              QByteArray(R"({"type":"user","cwd":"/w/demo","message":{"role":"user","content":"hi"}})") + "\n");
        write(dir.path() + "/projects/-w-demo/mine.jsonl",
              QByteArray(R"({"type":"user","cwd":"/w/demo","message":{"role":"user","content":"hi"}})") + "\n");
        write(dir.path() + "/projects/-w-demo/gone.jsonl",
              QByteArray(R"({"type":"user","cwd":"/w/demo","message":{"role":"user","content":"hi"}})") + "\n");
        // pid 1 stands in for a terminal claude: always running, never ours.
        liveRecord(dir.path() + "/sessions/1.json", 1, "term", "idle");
        // This test process stands in for Vigil's own claude -p.
        const qint64 self = QCoreApplication::applicationPid();
        liveRecord(dir.path() + QString("/sessions/%1.json").arg(self), self, "mine", "busy");
        // A record whose process ended (wrong start time) counts for nothing.
        liveRecord(dir.path() + "/sessions/2.json", 1, "gone", "busy", "1");

        Sessions s(dir.path() + "/projects", nullptr, dir.path() + "/sessions", dir.path() + "/seen.json");
        QVERIFY(s.openInTerminal("term"));
        QVERIFY(s.find("term").value("inTerminal").toBool());
        QCOMPARE(s.find("term").value("pid").toLongLong(), qint64(1));
        QVERIFY(!s.openInTerminal("mine"));
        QVERIFY(!s.find("mine").value("inTerminal").toBool());
        QCOMPARE(s.find("mine").value("state").toString(), QString("working"));
        QVERIFY(!s.openInTerminal("gone"));
        QVERIFY(!s.openInTerminal("nobody"));
        QVERIFY(!s.openInTerminal(""));

        // Two copies of one chat (the bug's aftermath): the terminal's wins.
        liveRecord(dir.path() + "/sessions/3.json", 1, "mine", "idle");
        QVERIFY(s.openInTerminal("mine"));
        bool ok = false;
        const auto live = Activity::liveSessions(dir.path() + "/sessions", &ok,
                                                 [self](qint64 pid) { return pid == self; });
        QVERIFY(ok);
        QVERIFY(!live.value("mine").ours);
        QCOMPARE(live.value("mine").pid, qint64(1));
        QCOMPARE(live.value("mine").status, QString("busy"));

        // The terminal closes: its record goes, and the chat is free again.
        QFile::remove(dir.path() + "/sessions/1.json");
        QVERIFY(!s.openInTerminal("term"));
        s.refresh();
        QVERIFY(!s.find("term").value("inTerminal").toBool());
    }

    // ---- Steering terminal chats through the PreToolUse hook.

    void steeringHookIsAddedAndRemovedCleanly() {
        QTemporaryDir dir;
        const QString settings = dir.path() + "/settings.json";
        const QByteArray before =
            R"({"model":"opus","hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"guard.sh"}]}],)"
            R"("Stop":[{"hooks":[{"type":"command","command":"ding"}]}]}})";
        write(settings, before);
        Steering s(nullptr, settings, dir.path() + "/notes", "\"/usr/bin/vigil\" --steer-hook");
        QVERIFY(!s.installed());

        QVERIFY(s.install());
        QVERIFY(s.installed());
        QVERIFY(s.install());  // twice adds it once
        QJsonObject root = read(settings);
        QCOMPARE(root.value("model").toString(), QString("opus"));
        const QJsonArray pre = root.value("hooks").toObject().value("PreToolUse").toArray();
        QCOMPARE(pre.size(), 2);
        // The permission hook goes in with it, with time to wait for you.
        const QJsonArray ask = root.value("hooks").toObject().value("PermissionRequest").toArray();
        QCOMPARE(ask.size(), 1);
        const QJsonObject askHook = ask.at(0).toObject().value("hooks").toArray().at(0).toObject();
        QCOMPARE(askHook.value("command").toString(), QString("\"/usr/bin/vigil\" --permission-hook"));
        QCOMPARE(askHook.value("timeout").toInt(), 90);
        const QJsonObject ours = pre.at(1).toObject();
        QCOMPARE(ours.value("matcher").toString(), QString("*"));
        QCOMPARE(ours.value("hooks").toArray().at(0).toObject().value("command").toString(),
                 QString("\"/usr/bin/vigil\" --steer-hook"));
        QCOMPARE(ours.value("hooks").toArray().at(0).toObject().value("type").toString(), QString("command"));
        // The untouched original is kept beside it.
        QFile backup(settings + ".vigil-backup");
        QVERIFY(backup.open(QIODevice::ReadOnly));
        QCOMPARE(backup.readAll(), before);

        QVERIFY(s.uninstall());
        QVERIFY(!s.installed());
        root = read(settings);
        QCOMPARE(root.value("model").toString(), QString("opus"));
        QCOMPARE(root.value("hooks").toObject().value("PreToolUse").toArray().size(), 1);
        QVERIFY(!root.value("hooks").toObject().contains("PermissionRequest"));
        QVERIFY(root.value("hooks").toObject().contains("Stop"));
    }

    void olderInstallGetsThePermissionHookAdded() {
        QTemporaryDir dir;
        const QString settings = dir.path() + "/settings.json";
        // Milestone 1 added only the steer hook.
        write(settings, R"({"hooks":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"vigil --steer-hook"}]}]}})");
        Steering s(nullptr, settings, dir.path() + "/state/steer", "vigil --steer-hook");
        QVERIFY(!s.installed());
        QVERIFY(s.install());
        QVERIFY(s.installed());
        const QJsonObject hooks = read(settings).value("hooks").toObject();
        QCOMPARE(hooks.value("PreToolUse").toArray().size(), 1);
        QCOMPARE(hooks.value("PermissionRequest").toArray().size(), 1);
    }

    void permissionHookStaysOutOfTheWayWhenVigilIsClosed() {
        QTemporaryDir dir;
        QElapsedTimer t;
        t.start();
        // No heartbeat: say nothing at once, so the terminal asks.
        QCOMPARE(Steering::runPermissionHook(askInput(), dir.path(), 5000), QByteArray());
        QVERIFY(t.elapsed() < 1000);
        QVERIFY(!QFile::exists(dir.path() + "/ask/abcd1234-0000.json"));
    }

    void permissionHookPassesOnYourAllow() {
        QTemporaryDir dir;
        alive(dir.path());
        std::thread answerer([&] {
            Steering s(nullptr, dir.path() + "/settings.json", dir.path() + "/steer", "vigil --steer-hook");
            for (int i = 0; i < 100 && !s.allow("abcd1234-0000"); ++i)
                QThread::msleep(20);
        });
        const QByteArray out = Steering::runPermissionHook(askInput(), dir.path(), 4000, 20);
        answerer.join();
        const QJsonObject decision = QJsonDocument::fromJson(out).object().value("hookSpecificOutput").toObject();
        QCOMPARE(decision.value("hookEventName").toString(), QString("PermissionRequest"));
        QCOMPARE(decision.value("decision").toObject().value("behavior").toString(), QString("allow"));
        // Both files are cleared.
        QVERIFY(!QFile::exists(dir.path() + "/ask/abcd1234-0000.json"));
        QVERIFY(!QFile::exists(dir.path() + "/answer/abcd1234-0000.json"));
    }

    void permissionHookPassesOnYourDenyAndWords() {
        QTemporaryDir dir;
        alive(dir.path());
        std::thread answerer([&] {
            Steering s(nullptr, dir.path() + "/settings.json", dir.path() + "/steer", "vigil --steer-hook");
            for (int i = 0; i < 100; ++i) {
                s.refreshRequests();
                const QVariantMap r = s.requests().value("abcd1234-0000").toMap();
                if (!r.isEmpty()) {
                    // The card shows the request in plain words.
                    QCOMPARE(r.value("words").toString(), QString("Running rm -rf build"));
                    QCOMPARE(r.value("detail").toString(), QString("rm -rf build"));
                    QVERIFY(s.deny("abcd1234-0000", "Only delete build/tmp"));
                    return;
                }
                QThread::msleep(20);
            }
        });
        const QByteArray out = Steering::runPermissionHook(askInput(), dir.path(), 4000, 20);
        answerer.join();
        const QJsonObject decision = QJsonDocument::fromJson(out).object()
                                         .value("hookSpecificOutput").toObject().value("decision").toObject();
        QCOMPARE(decision.value("behavior").toString(), QString("deny"));
        QVERIFY(decision.value("message").toString().contains("Only delete build/tmp"));
    }

    void permissionHookFallsBackToTheTerminal() {
        QTemporaryDir dir;
        alive(dir.path());
        // An answer to some earlier request never counts.
        QDir().mkpath(dir.path() + "/answer");
        QDir().mkpath(dir.path() + "/answer");
        write(dir.path() + "/answer/abcd1234-0000.json", R"({"request":"old","behavior":"allow"})");
        QElapsedTimer t;
        t.start();
        QCOMPARE(Steering::runPermissionHook(askInput(), dir.path(), 400, 20), QByteArray());
        QVERIFY(t.elapsed() >= 380);
        QVERIFY(!QFile::exists(dir.path() + "/ask/abcd1234-0000.json"));
        // And a late click does nothing.
        Steering s(nullptr, dir.path() + "/settings.json", dir.path() + "/steer", "vigil --steer-hook");
        QVERIFY(!s.allow("abcd1234-0000"));
    }

    void steeringNeverRewritesABrokenSettingsFile() {
        QTemporaryDir dir;
        const QString settings = dir.path() + "/settings.json";
        write(settings, "{ this is not json");
        Steering s(nullptr, settings, dir.path() + "/notes", "vigil --steer-hook");
        QVERIFY(!s.install());
        QVERIFY(!s.error().isEmpty());
        QFile f(settings);
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(f.readAll(), QByteArray("{ this is not json"));

        // No file at all is fine: it is created with just the hook.
        Steering fresh(nullptr, dir.path() + "/new/settings.json", dir.path() + "/notes", "vigil --steer-hook");
        QVERIFY(fresh.install());
        QVERIFY(fresh.installed());
        QVERIFY(fresh.uninstall());
        QVERIFY(read(dir.path() + "/new/settings.json").isEmpty());
    }

    void steeringHookBlocksOnlyWhenThereIsANote() {
        QTemporaryDir dir;
        const QString notes = dir.path() + "/notes";
        Steering s(nullptr, dir.path() + "/settings.json", notes, "vigil --steer-hook");
        const QByteArray input = R"({"session_id":"abcd1234-0000","hook_event_name":"PreToolUse","tool_name":"Bash"})";
        QString reason;
        QCOMPARE(Steering::runHook(input, notes, &reason), 0);
        QVERIFY(reason.isEmpty());

        QVERIFY(s.steer("abcd1234-0000", "Use the smaller fix"));
        QCOMPARE(s.pending("abcd1234-0000").value("action").toString(), QString("steer"));
        QCOMPARE(Steering::runHook(input, notes, &reason), 2);
        QVERIFY(reason.contains("Use the smaller fix"));
        // Used once: the next tool call goes ahead.
        QVERIFY(s.pending("abcd1234-0000").isEmpty());
        reason.clear();
        QCOMPARE(Steering::runHook(input, notes, &reason), 0);

        QVERIFY(s.stop("abcd1234-0000"));
        QCOMPARE(Steering::runHook(input, notes, &reason), 2);
        QVERIFY(reason.contains("Stop"));

        // A cancelled note, an empty steer, or an odd session id do nothing.
        QVERIFY(s.stop("abcd1234-0000"));
        s.cancel("abcd1234-0000");
        QCOMPARE(Steering::runHook(input, notes, &reason), 0);
        QVERIFY(!s.steer("abcd1234-0000", "   "));
        QVERIFY(!s.stop("../../etc/passwd"));
        QCOMPARE(Steering::runHook(R"({"session_id":"../x"})", notes, &reason), 0);
    }

    void staleSteeringNoteIsIgnored() {
        QTemporaryDir dir;
        const QString notes = dir.path() + "/notes";
        QDir().mkpath(notes);
        const qint64 old = QDateTime::currentMSecsSinceEpoch() - 60LL * 60 * 1000;
        write(notes + "/abcd1234-0000.json", R"({"action":"stop","at":)" + QByteArray::number(old) + "}");
        QString reason;
        QCOMPARE(Steering::runHook(R"({"session_id":"abcd1234-0000"})", notes, &reason), 0);
        QVERIFY(!QFile::exists(notes + "/abcd1234-0000.json"));
    }

    // ---- What changed ----------------------------------------------------

    void linesAreCountedWithoutTheSameOnes() {
        int add = 0, rem = 0;
        Activity::countLines("a\nb\nc\n", "a\nB\nB2\nc\n", &add, &rem);
        QCOMPARE(add, 2);
        QCOMPARE(rem, 1);
        Activity::countLines("", "one\ntwo\n", &add, &rem);
        QCOMPARE(add, 2);
        QCOMPARE(rem, 0);
        Activity::countLines("same", "same", &add, &rem);
        QCOMPARE(add + rem, 0);
    }

    void testCommandsAreRecognised() {
        for (const char *c : {"npm test", "npm run test -- --watch=false", "cd app && pytest -q", "cargo test",
                              "go test ./...", "bin/test", "python -m unittest", "yarn test 2>&1 | tail"})
            QVERIFY2(Activity::isTestCommand(c), c);
        for (const char *c : {"npm run build", "git status", "cat test.txt", "ls tests/", "echo latest"})
            QVERIFY2(!Activity::isTestCommand(c), c);
    }

    void finishedTurnSaysWhatChanged() {
        const Activity::Tail tail = Activity::parse(
            prompt("old prompt") + tool("x", "Edit", R"({"file_path":"/w/old.ts","old_string":"a","new_string":"b"})")
            + result("x") + said("Done before", "end_turn")
            + prompt("fix the button")
            + tool("t1", "Read", R"({"file_path":"/w/src/App.tsx"})") + result("t1")
            + tool("t2", "Edit", R"({"file_path":"/w/src/App.tsx","old_string":"<A />\n<B />","new_string":"<B />\n<A />\n<C />"})")
            + result("t2")
            + tool("t3", "Write", R"({"file_path":"/w/src/new.css","content":"a\nb\nc\n"})") + result("t3")
            + tool("t4", "Bash", R"({"command":"npm test"})")
            + R"({"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t4","is_error":true,"content":"Tests: 2 failed, 40 passed, 42 total"}]}})" "\n"
            + said("Fixed, but two tests fail.", "end_turn"));
        const QVariantMap c = Activity::summarize(tail.turn);
        const QVariantList files = c.value("files").toList();
        // The earlier turn's file is not in it.
        QCOMPARE(files.size(), 2);
        QCOMPARE(files.at(0).toMap().value("name").toString(), QString("App.tsx"));
        QCOMPARE(files.at(0).toMap().value("added").toInt(), 3);
        QCOMPARE(files.at(0).toMap().value("removed").toInt(), 2);
        QVERIFY(files.at(1).toMap().value("created").toBool());
        QCOMPARE(files.at(1).toMap().value("added").toInt(), 3);
        const QVariantMap test = c.value("tests").toList().value(0).toMap();
        QVERIFY(!test.value("passed").toBool());
        QCOMPARE(test.value("counts").toString(), QString("2 failed, 40 passed"));
        QCOMPARE(c.value("words").toString(),
                 QString::fromUtf8("Changed 2 files (+6 −2). Tests failed (2 failed, 40 passed)."));
    }

    void readingOnlyChangesNothing() {
        const Activity::Tail tail = Activity::parse(prompt("what is this") + tool("r", "Read", R"({"file_path":"/w/a"})")
                                                    + result("r") + said("It is a.", "end_turn"));
        QCOMPARE(Activity::summarize(tail.turn).value("words").toString(), QString());
    }

    void failedEditIsNotAChange() {
        const Activity::Tail tail = Activity::parse(
            prompt("go") + tool("e", "Edit", R"({"file_path":"/w/a","old_string":"x","new_string":"y"})")
            + R"({"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"e","is_error":true,"content":"not found"}]}})" "\n"
            + said("Couldn't.", "end_turn"));
        QCOMPARE(Activity::summarize(tail.turn).value("files").toList().size(), 0);
    }

    void sessionsCarryTheChangesOfADoneChat() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("projects/-w-demo");
        write(dir.path() + "/projects/-w-demo/s1.jsonl",
              prompt("go") + tool("e", "Edit", R"({"file_path":"/w/a","old_string":"x","new_string":"y"})")
                  + result("e") + said("Done.", "end_turn"));
        Sessions s(dir.path() + "/projects", nullptr, dir.path() + "/no-live-records", dir.path() + "/seen.json");
        const QVariantMap item = s.find("s1");
        QCOMPARE(item.value("state").toString(), QString("done"));
        const QVariantMap changes = item.value("changes").toMap();
        QCOMPARE(changes.value("files").toList().size(), 1);
        QVERIFY(changes.value("words").toString().contains(QString::fromUtf8("(+1 −1)")));
    }

    // ---- Project map ----------------------------------------------------

    void agentsSayWhichFileTheyAreOn() {
        const Activity::Tail tail = Activity::parse(
            prompt("go") + tool("r", "Read", R"({"file_path":"src/a.ts"})") + result("r")
            + tool("e", "Edit", R"({"file_path":"/w/demo/src/b.ts","old_string":"x","new_string":"y"})"));
        QCOMPARE(tail.lastPath, QString("/w/demo/src/b.ts"));
        const Activity::Tail before = Activity::parse(prompt("go") + tool("r", "Read", R"({"file_path":"src/a.ts"})"));
        QCOMPARE(before.lastPath, QString("/w/demo/src/a.ts")); // relative to the chat's folder
        const Activity::Tail fresh = Activity::parse(before.lastPath.isEmpty() ? QByteArray() : prompt("new turn"));
        QCOMPARE(fresh.lastPath, QString());
    }

    void treemapFillsTheSpaceWithoutOverlap() {
        const QList<double> weights{50, 25, 12, 8, 5};
        const QList<QRectF> r = ProjectMap::treemap(weights, 1.6);
        QCOMPARE(r.size(), 5);
        double area = 0;
        for (int i = 0; i < r.size(); ++i) {
            area += r[i].width() * r[i].height();
            QVERIFY(r[i].left() >= -1e-9 && r[i].right() <= 1 + 1e-9);
            QVERIFY(r[i].top() >= -1e-9 && r[i].bottom() <= 1 + 1e-9);
            for (int j = i + 1; j < r.size(); ++j)
                QVERIFY(r[i].intersected(r[j]).width() * r[i].intersected(r[j]).height() < 1e-9);
        }
        QVERIFY(std::abs(area - 1.0) < 1e-6);
        // Sized by weight: the biggest gets half.
        QVERIFY(std::abs(r[0].width() * r[0].height() - 0.5) < 1e-6);
    }

    void foldersBecomeBlocks() {
        QStringList files{"README.md", "docs/a.md"};
        for (int i = 0; i < 30; ++i)
            files << QString("src/board/f%1.ts").arg(i);
        for (int i = 0; i < 10; ++i)
            files << QString("src/api/g%1.ts").arg(i);
        files << "src/main.ts";
        const auto groups = ProjectMap::group(files, 12);
        // src holds most files, so it is split one level deeper.
        QStringList dirs;
        for (const auto &g : groups)
            dirs << g.dir;
        QCOMPARE(dirs.first(), QString("src/board"));
        QVERIFY(dirs.contains("src/api"));
        QVERIFY(dirs.contains("src"));   // src/main.ts
        QVERIFY(dirs.contains(""));      // README.md, at the top
        QVERIFY(!dirs.contains("src/board/f0.ts"));
        // Too many folders: the smallest are grouped together.
        QStringList many;
        for (int i = 0; i < 20; ++i)
            for (int j = 0; j <= i; ++j)
                many << QString("d%1/x%2").arg(i).arg(j);
        const auto capped = ProjectMap::group(many, 5);
        QCOMPARE(capped.size(), 5);
        QCOMPARE(capped.last().dir, QString("…"));
    }

    void projectFilesHonourGitignore() {
        QTemporaryDir dir;
        const auto run = [&](const QStringList &args) {
            QProcess p;
            p.setWorkingDirectory(dir.path());
            p.start("git", args);
            return p.waitForFinished(5000) && p.exitCode() == 0;
        };
        write(dir.path() + "/.gitignore", "build/\n*.log\n");
        QDir(dir.path()).mkpath("src");
        QDir(dir.path()).mkpath("build");
        write(dir.path() + "/src/app.ts", "x");
        write(dir.path() + "/build/out.js", "x");
        write(dir.path() + "/debug.log", "x");
        if (!run({"init", "-q"}))
            QSKIP("git is not available");
        bool cut = false;
        QCOMPARE(ProjectMap::listFiles(dir.path(), 100, &cut), (QStringList{".gitignore", "src/app.ts"}));
        QVERIFY(!cut);
        QCOMPARE(ProjectMap::listFiles(dir.path(), 1, &cut).size(), 1);
        QVERIFY(cut);
    }

    void mapOutsideGitSkipsBuildOutput() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("src");
        QDir(dir.path()).mkpath("node_modules/x");
        QDir(dir.path()).mkpath(".cache");
        write(dir.path() + "/src/a.py", "x");
        write(dir.path() + "/node_modules/x/i.js", "x");
        write(dir.path() + "/.cache/c", "x");
        ProjectMap map;
        map.setRoot(dir.path());
        QVERIFY(map.loading());  // listed on a worker thread
        QTRY_VERIFY(!map.loading());
        QCOMPARE(map.fileCount(), 1);
        QCOMPARE(map.blocks().value(0).toMap().value("label").toString(), QString("src"));
        QCOMPARE(map.blockOf(dir.path() + "/src/a.py"), 0);
        QCOMPARE(map.blockOf(dir.path() + "/node_modules/x/i.js"), -1);
    }

    // ---- Pictures -------------------------------------------------------

    void picturePathsAreFoundOnlyWhenSafe() {
        QTemporaryDir dir;
        const QString shot = picture(dir.path() + "/shots/board.png", 40, 20);
        picture(dir.path() + "/b.jpg", 10, 10);
        write(dir.path() + "/broken.png", "not a picture at all");
        const QString text = "Saved to " + shot + ". Also b.jpg, missing.png, " + dir.path() + "/broken.png, "
                             "https://example.com/x.png and file://" + shot + " again.";
        const QStringList found = Images::pathsIn(text, dir.path());
        // In order, each once; no web address, missing or broken file.
        QCOMPARE(found, (QStringList{shot, dir.path() + "/b.jpg"}));
        QVERIFY(Images::pathsIn("see shots/board.png", "").isEmpty()); // relative needs a folder
        QCOMPARE(Images::pathsIn("see shots/board.png", dir.path()), QStringList{shot});
    }

    void hugePicturesAreSkipped() {
        QTemporaryDir dir;
        const QString wide = picture(dir.path() + "/wide.png", Images::kMaxSide + 1, 1);
        QVERIFY(!Images::usable(wide));
        QVERIFY(Images::usable(picture(dir.path() + "/ok.png", 100, 100)));
        QVERIFY(!Images::usable(dir.path() + "/nothing.png"));
        QVERIFY(!Images::usable(dir.path()));  // a folder named like one is not a file
    }

    void pastedPicturesAreSavedOnce() {
        QTemporaryDir dir;
        const QByteArray png = pictureBytes(30, 30);
        const QJsonObject block{{"type", "image"},
                                {"source", QJsonObject{{"type", "base64"}, {"media_type", "image/png"},
                                                       {"data", QString::fromLatin1(png.toBase64())}}}};
        const QString saved = Images::fromBlock(block, dir.path() + "/cache");
        QVERIFY(saved.endsWith(".png"));
        QVERIFY(Images::usable(saved));
        QCOMPARE(Images::fromBlock(block, dir.path() + "/cache"), saved);
        QJsonObject junk = block;
        junk["source"] = QJsonObject{{"type", "base64"}, {"media_type", "image/png"}, {"data", "bm90IGEgcGljdHVyZQ=="}};
        QCOMPARE(Images::fromBlock(junk, dir.path() + "/cache"), QString());
        // Pictures by web address are never fetched.
        junk["source"] = QJsonObject{{"type", "url"}, {"url", "https://example.com/x.png"}};
        QCOMPARE(Images::fromBlock(junk, dir.path() + "/cache"), QString());
    }

    void transcriptShowsThePicturesInAChat() {
        QTemporaryDir dir;
        const QString shot = picture(dir.path() + "/shot.png", 40, 20);
        const QByteArray png = pictureBytes(8, 8).toBase64();
        Transcript t;
        t.setImageCache(dir.path() + "/cache");
        const auto line = [](const QJsonObject &o) { return QJsonDocument(o).toJson(QJsonDocument::Compact); };
        const auto message = [](const QString &type, const QJsonArray &content) {
            return QJsonObject{{"type", type}, {"message", QJsonObject{{"content", content}}}};
        };
        QJsonObject prompt = message("user", QJsonArray{
            QJsonObject{{"type", "image"}, {"source", QJsonObject{{"type", "base64"}, {"media_type", "image/png"},
                                                                  {"data", QString::fromLatin1(png)}}}},
            QJsonObject{{"type", "text"}, {"text", "make it look like this"}}});
        prompt["cwd"] = dir.path();
        t.consumeLine(line(prompt));
        t.consumeLine(line(message("assistant", QJsonArray{QJsonObject{
            {"type", "tool_use"}, {"id", "r1"}, {"name", "Read"}, {"input", QJsonObject{{"file_path", shot}}}}})));
        t.consumeLine(line(message("user", QJsonArray{QJsonObject{
            {"type", "tool_result"}, {"tool_use_id", "r1"}, {"content", "image"}}})));
        t.consumeLine(line(message("assistant", QJsonArray{QJsonObject{{"type", "text"}, {"text", "Here it is: shot.png"}}})));
        // One row for the prompt and its picture, the Read, the reply.
        QCOMPARE(t.rowCount(), 3);
        const QStringList pasted = t.get(0).value("images").toStringList();
        QCOMPARE(pasted.size(), 1);
        QVERIFY(pasted.first().startsWith(dir.path() + "/cache/"));
        QCOMPARE(t.get(1).value("images").toStringList(), QStringList{shot});
        QCOMPARE(t.get(2).value("images").toStringList(), QStringList{shot});
        QCOMPARE(t.allImages(), (QStringList{pasted.first(), shot}));
    }

    void boardGetsTheTurnsPictures() {
        QTemporaryDir dir;
        const QString shot = picture(dir.path() + "/after.png", 20, 20);
        const QString old = picture(dir.path() + "/old.png", 20, 20);
        const Activity::Tail tail = Activity::parse(
            prompt("before") + said("See " + old.toUtf8(), "end_turn")
            + prompt("check the page") + tool("s", "Bash", R"({"command":"shoot"})")
            + R"({"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"s","content":"Saved )"
            + shot.toUtf8() + R"("}]}})" "\n"
            + said("Looks right now.", "end_turn"));
        QCOMPARE(tail.images, QStringList{shot});
    }

#ifndef Q_MOC_RUN
private:
    static QByteArray pictureBytes(int w, int h) {
        QImage image(w, h, QImage::Format_RGB32);
        image.fill(Qt::darkGray);
        QByteArray bytes;
        QBuffer buffer(&bytes);
        buffer.open(QIODevice::WriteOnly);
        image.save(&buffer, "PNG");
        return bytes;
    }
    static QString picture(const QString &path, int w, int h) {
        QDir().mkpath(QFileInfo(path).absolutePath());
        QImage image(w, h, QImage::Format_RGB32);
        image.fill(Qt::darkGray);
        image.save(path);
        return path;
    }
    static QByteArray askInput() {
        return R"({"session_id":"abcd1234-0000","hook_event_name":"PermissionRequest","tool_name":"Bash",)"
               R"("tool_input":{"command":"rm -rf build","description":"Delete build"}})";
    }
    static void alive(const QString &state) {
        QDir().mkpath(state);
        write(state + "/alive", QByteArray::number(QDateTime::currentMSecsSinceEpoch()));
    }
    static QJsonObject read(const QString &path) {
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    }
    // A Claude Code process record, as in ~/.claude/sessions. `start` is
    // the process's start time; by default the real one, so it counts.
    static void liveRecord(const QString &path, qint64 pid, const QString &sid, const QString &status,
                           const QString &start = {}) {
        QString procStart = start;
        if (procStart.isEmpty()) {
            QFile stat(QString("/proc/%1/stat").arg(pid));
            QVERIFY(stat.open(QIODevice::ReadOnly));
            const QByteArray s = stat.readAll();
            procStart = QString::fromLatin1(s.mid(s.lastIndexOf(')') + 2).split(' ').at(19));
        }
        write(path, QJsonDocument(QJsonObject{{"pid", pid}, {"sessionId", sid}, {"status", status},
                                              {"procStart", procStart}}).toJson(QJsonDocument::Compact));
    }
    static void write(const QString &path, const QByteArray &data) {
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
        f.write(data);
    }
    static QByteArray prompt(const QByteArray &text) {
        return R"({"type":"user","cwd":"/w/demo","message":{"role":"user","content":")" + text + "\"}}\n";
    }
    static QByteArray said(const QByteArray &text, const QByteArray &stop) {
        return R"({"type":"assistant","message":{"stop_reason":")" + stop + R"(","content":[{"type":"text","text":")" + text + "\"}]}}\n";
    }
    static QByteArray tool(const QByteArray &id, const QByteArray &name, const QByteArray &input) {
        return R"({"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use","id":")" + id
               + R"(","name":")" + name + R"(","input":)" + input + "}]}}\n";
    }
    static QByteArray result(const QByteArray &id) {
        return R"({"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":")" + id + "\",\"content\":\"ok\"}]}}\n";
    }
    static QByteArray mode(const QByteArray &m) {
        return R"({"type":"permission-mode","permissionMode":")" + m + "\"}\n";
    }
#endif
};
