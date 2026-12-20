#pragma once

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "chat.h"
#include "chats.h"
#include "sessions.h"
#include "transcript.h"

// Everything here uses made-up chat content; real logs are never copied.
class ClaudeTests : public QObject {
    Q_OBJECT

private slots:
    void lastReplyOfATurnSaysWhatChanged() {
        Transcript t;
        const QByteArray lines[] = {
            R"({"type":"user","message":{"role":"user","content":"Fix it"}})",
            R"({"type":"assistant","message":{"content":[{"type":"text","text":"Looking."}]}})",
            R"({"type":"assistant","message":{"content":[{"type":"tool_use","id":"e1","name":"Edit","input":{"file_path":"/w/a.txt","old_string":"x","new_string":"y\nz"}}]}})",
            R"({"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"e1","content":"ok"}]}})",
            R"({"type":"assistant","message":{"content":[{"type":"tool_use","id":"b1","name":"Bash","input":{"command":"bin/test"}}]}})",
            R"({"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"b1","content":"12 passed"}]}})",
            R"({"type":"assistant","message":{"content":[{"type":"text","text":"Fixed."}]}})",
            R"({"type":"user","message":{"role":"user","content":"Thanks"}})",
        };
        for (const QByteArray &l : lines)
            t.consumeLine(l);
        // Rows: prompt, Looking., Edit, Bash, Fixed., prompt.
        QVERIFY(t.turnChanges(1).isEmpty()); // not the last words
        const QVariantMap c = t.turnChanges(4);
        // ("1 file" or "1 files" depends on whether a translation is loaded.)
        QVERIFY(c.value("words").toString().endsWith(QString::fromUtf8("(+2 −1). Tests passed (12 passed).")));
        QCOMPARE(c.value("files").toList().value(0).toMap().value("name").toString(), QString("a.txt"));
    }

    void replayStepsAndFileCounts() {
        Transcript t;
        const QByteArray lines[] = {
            R"({"type":"user","message":{"role":"user","content":"Fix it"}})",
            R"({"type":"assistant","message":{"content":[{"type":"tool_use","id":"r1","name":"Read","input":{"file_path":"/w/a.txt"}}]}})",
            R"({"type":"assistant","message":{"content":[{"type":"tool_use","id":"e1","name":"Edit","input":{"file_path":"/w/a.txt","old_string":"x","new_string":"y\nz"}}]}})",
            R"({"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"e1","content":"ok"}]}})",
            R"({"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"TodoWrite","input":{"todos":[]}}]}})",
            R"({"type":"assistant","message":{"content":[{"type":"tool_use","id":"b1","name":"Bash","input":{"command":"npm test"}}]}})",
            R"({"type":"assistant","message":{"content":[{"type":"text","text":"Done."}]}})",
        };
        for (const QByteArray &l : lines)
            t.consumeLine(l);
        const QVariantList steps = t.replaySteps();
        QCOMPARE(steps.size(), 4); // prompt, read, edit, run; no to-do, no text
        QCOMPARE(steps.at(0).toMap().value("kind").toString(), QString("prompt"));
        QCOMPARE(steps.at(0).toMap().value("words").toString(), QString("Fix it"));
        QCOMPARE(steps.at(1).toMap().value("words").toString(), QString("Reading a.txt"));
        QCOMPARE(steps.at(2).toMap().value("kind").toString(), QString("edit"));
        QCOMPARE(steps.at(2).toMap().value("path").toString(), QString("/w/a.txt"));
        QCOMPARE(steps.at(3).toMap().value("words").toString(), QString("Running npm test"));
        const QVariantMap file = t.fileSummary().value(0).toMap();
        QCOMPARE(file.value("added").toInt(), 2);
        QCOMPARE(file.value("removed").toInt(), 1);
    }

    void transcriptParsesLog() {
        QTemporaryDir dir;
        const QString file = dir.path() + "/abc-123.jsonl";
        writeFile(file, sampleLog());

        Transcript t;
        QSignalSpy loaded(&t, &Transcript::loaded);
        t.load(file);
        QCOMPARE(loaded.count(), 1);
        QCOMPARE(t.sessionId(), QString("abc-123"));
        QCOMPARE(t.cwd(), QString("/work/demo"));
        QCOMPARE(t.title(), QString("Fix the demo"));
        QCOMPARE(t.touchedFiles(), (QStringList{"/work/demo/a.txt", "/work/demo/b.txt"}));

        // user, thinking, assistant, Edit, Bash, Write, notice, user (the
        // sidechain line, the meta line and the tool_result line add no rows).
        QCOMPARE(t.rowCount(), 8);
        QCOMPARE(t.get(0).value("kind").toString(), QString("user"));
        QCOMPARE(t.get(0).value("text").toString(), QString("Please fix it"));
        QCOMPARE(t.get(1).value("kind").toString(), QString("thinking"));
        QCOMPARE(t.get(2).value("kind").toString(), QString("assistant"));
        QCOMPARE(t.get(2).value("text").toString(), QString("On it."));

        const QVariantMap edit = t.get(3);
        QCOMPARE(edit.value("kind").toString(), QString("tool"));
        QCOMPARE(edit.value("tool").toString(), QString("Edit"));
        QCOMPARE(edit.value("filePath").toString(), QString("/work/demo/a.txt"));
        QCOMPARE(edit.value("oldText").toString(), QString("old line"));
        QCOMPARE(edit.value("newText").toString(), QString("new line"));
        QVERIFY(edit.value("done").toBool());
        QCOMPARE(edit.value("result").toString(), QString("File updated"));
        QVERIFY(!edit.value("isError").toBool());

        const QVariantMap bash = t.get(4);
        QCOMPARE(bash.value("summary").toString(), QString("make test"));
        QVERIFY(bash.value("done").toBool());
        QVERIFY(bash.value("isError").toBool());
        QCOMPARE(bash.value("result").toString(), QString("boom\nline two"));

        QCOMPARE(t.get(5).value("newText").toString(), QString("hello"));
        QCOMPARE(t.get(6).value("kind").toString(), QString("notice"));
        QCOMPARE(t.get(6).value("text").toString(), QString("/compact"));
        QCOMPARE(t.get(7).value("text").toString(), QString("Thanks"));
        QVERIFY(t.get(0).value("time").toDateTime().isValid());
        QVERIFY(t.get(99).isEmpty());
    }

    void transcriptFollowsAppends() {
        QTemporaryDir dir;
        const QString file = dir.path() + "/live.jsonl";
        writeFile(file, userLine("one") + "\n");

        Transcript t;
        t.load(file);
        QCOMPARE(t.rowCount(), 1);
        QSignalSpy counts(&t, &Transcript::countChanged);

        // A line written in two halves must not be parsed until it is whole.
        const QByteArray second = userLine("two") + "\n";
        appendFile(file, second.left(20));
        QTest::qWait(700);
        QCOMPARE(t.rowCount(), 1);
        appendFile(file, second.mid(20) + userLine("three") + "\n");
        QTRY_COMPARE(t.rowCount(), 3);
        QVERIFY(counts.count() >= 1);
        QCOMPARE(t.get(2).value("text").toString(), QString("three"));

        // Shrinking the file reloads it.
        writeFile(file, userLine("fresh") + "\n");
        QTRY_COMPARE(t.rowCount(), 1);
        QCOMPARE(t.get(0).value("text").toString(), QString("fresh"));
    }

    void workLogReasonsAndFiles() {
        QTemporaryDir dir;
        const QString file = dir.path() + "/work.jsonl";
        QByteArray log;
        log += userLine("start") + "\n";
        log += workLine(R"("type":"assistant","uuid":"a1","message":{"content":[{"type":"text","text":"  First I fix a.  "}]})");
        log += workTool("t1", "Edit", R"({"file_path":"/work/demo/src/a.txt","old_string":"x","new_string":"y"})");
        log += workResult("t1", false);
        log += workTool("t2", "Write", R"({"file_path":"/work/demo/new.txt","content":"hi"})");
        log += workResult("t2", false);
        log += workLine(R"("type":"assistant","uuid":"a2","message":{"content":[{"type":"text","text":"Now a again."}]})");
        log += workTool("t3", "Edit", R"({"file_path":"/work/demo/src/a.txt","old_string":"y","new_string":"z"})");
        log += workResult("t3", true);
        log += workTool("t4", "Write", R"({"file_path":"/elsewhere/c.txt","content":"c"})");
        log += workTool("t5", "Read", R"({"file_path":"/work/demo/r.txt"})");
        log += workTool("t6", "TodoWrite", R"({"todos":[{"content":"Do A","activeForm":"Doing A","status":"in_progress"},{"content":"Do B","activeForm":"Doing B","status":"pending"}]})");
        writeFile(file, log);

        Transcript t;
        t.load(file);
        // Rows: 0 user, 1 text, 2 Edit, 3 Write, 4 text, 5 Edit, 6 Write, 7 Read, 8 TodoWrite.
        QCOMPARE(t.rowCount(), 9);
        QCOMPARE(t.get(2).value("reason").toString(), QString("First I fix a."));
        QCOMPARE(t.get(3).value("reason").toString(), QString("First I fix a."));
        QCOMPARE(t.get(5).value("reason").toString(), QString("Now a again."));
        QCOMPARE(t.get(7).value("reason").toString(), QString("Now a again."));

        const QVariantList sum = t.fileSummary();
        QCOMPARE(sum.size(), 3);
        // Newest touched first: c.txt (still in flight), a.txt, then new.txt.
        const QVariantMap c = sum[0].toMap();
        QCOMPARE(c.value("path").toString(), QString("/elsewhere/c.txt"));
        QVERIFY(c.value("active").toBool());
        QCOMPARE(c.value("dir").toString(), QString("/elsewhere"));
        QCOMPARE(t.activeFile(), QString("/elsewhere/c.txt"));
        const QVariantMap a = sum[1].toMap();
        QCOMPARE(a.value("name").toString(), QString("a.txt"));
        QCOMPARE(a.value("dir").toString(), QString("src"));
        QCOMPARE(a.value("edits").toInt(), 2);
        QCOMPARE(a.value("failed").toInt(), 1);
        QVERIFY(!a.value("created").toBool());
        QVERIFY(!a.value("active").toBool());
        QCOMPARE(a.value("lastReason").toString(), QString("Now a again."));
        const QVariantMap n = sum[2].toMap();
        QVERIFY(n.value("created").toBool());
        QCOMPARE(n.value("dir").toString(), QString());

        const QVariantList edits = t.fileEdits("/work/demo/src/a.txt");
        QCOMPARE(edits.size(), 2);
        QCOMPARE(edits[0].toMap().value("newText").toString(), QString("y"));
        QCOMPARE(edits[1].toMap().value("newText").toString(), QString("z"));
        QVERIFY(edits[1].toMap().value("isError").toBool());
        QVERIFY(edits[0].toMap().value("row").toInt() < edits[1].toMap().value("row").toInt());

        QCOMPARE(t.todos().size(), 2);
        QCOMPARE(t.todos()[0].toMap().value("status").toString(), QString("in_progress"));
        QCOMPARE(t.todos()[1].toMap().value("activeForm").toString(), QString("Doing B"));

        // A new user prompt resets the reason.
        t.consumeLine(userLine("next"));
        t.consumeLine(workTool("t9", "Bash", R"({"command":"ls"})").trimmed());
        QCOMPARE(t.get(t.rowCount() - 1).value("reason").toString(), QString());
    }

    void workChangedIsEmitted() {
        QTemporaryDir dir;
        const QString file = dir.path() + "/w.jsonl";
        writeFile(file, userLine("hi") + "\n");
        Transcript t;
        QSignalSpy work(&t, &Transcript::workChanged);
        t.load(file);
        QCOMPARE(work.count(), 1); // once after load

        t.consumeLine(workTool("e1", "Edit", R"({"file_path":"/work/demo/a","old_string":"a","new_string":"b"})").trimmed());
        QCOMPARE(work.count(), 2);
        QCOMPARE(t.activeFile(), QString("/work/demo/a"));
        t.consumeLine(workResult("e1", false).trimmed());
        QCOMPARE(work.count(), 3);
        QCOMPARE(t.activeFile(), QString());
        t.consumeLine(workTool("g1", "TodoWrite", R"({"todos":[]})").trimmed());
        QCOMPARE(work.count(), 4);
        // Unrelated tools do not disturb the work log.
        t.consumeLine(workTool("h1", "Bash", R"({"command":"ls"})").trimmed());
        QCOMPARE(work.count(), 4);
    }

    void helperAgentsNestUnderTheirChat() {
        QTemporaryDir dir;
        const QString project = dir.path() + "/-work-demo";
        QDir().mkpath(project + "/main-1/subagents");
        writeFile(project + "/main-1.jsonl", userLine("build it") + "\n");

        // A helper agent: every line is a side chat, plus a small meta file.
        auto line = [](const QString &type, const QJsonValue &content) {
            QJsonObject o{{"type", type}, {"isSidechain", true}, {"uuid", type + "-1"},
                          {"timestamp", "2026-01-02T03:04:05.000Z"}, {"cwd", "/work/demo"},
                          {"message", QJsonObject{{"role", type}, {"content", content}}}};
            return QJsonDocument(o).toJson(QJsonDocument::Compact) + "\n";
        };
        writeFile(project + "/main-1/subagents/agent-x1.jsonl",
                  line("user", QString("Write the parser")) +
                  line("assistant", QJsonArray{QJsonObject{{"type", "text"}, {"text", QString("Parser done.")}}}));
        writeFile(project + "/main-1/subagents/agent-x1.meta.json",
                  QJsonDocument(QJsonObject{{"description", "Parser for the logs"}, {"model", "sonnet"},
                                            {"finished", true}}).toJson());

        Sessions sessions(dir.path());
        QCOMPARE(sessions.sessions().size(), 1);  // the helper is not a chat of its own
        const QVariantList agents = sessions.sessions().first().toMap().value("agents").toList();
        QCOMPARE(agents.size(), 1);
        const QVariantMap agent = agents.first().toMap();
        QCOMPARE(agent.value("id").toString(), QString("x1"));
        QCOMPARE(agent.value("title").toString(), QString("Parser for the logs"));
        QCOMPARE(agent.value("model").toString(), QString("sonnet"));
        QVERIFY(agent.value("finished").toBool());
        QVERIFY(!agent.value("live").toBool());

        // Opening the helper's own log shows its lines, though they are side chats.
        Transcript t;
        t.load(agent.value("file").toString());
        QVERIFY(t.isAgent());
        QCOMPARE(t.rowCount(), 2);
        QCOMPARE(t.get(1).value("text").toString(), QString("Parser done."));
        QCOMPARE(QFileInfo(t.parentFile()).canonicalFilePath(), QFileInfo(project + "/main-1.jsonl").canonicalFilePath());

        // The main chat still hides side-chat lines.
        t.load(project + "/main-1.jsonl");
        QVERIFY(!t.isAgent());
        QVERIFY(t.parentFile().isEmpty());
    }

    void sessionsListsProjects() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("-work-demo");
        QDir(dir.path()).mkpath("-work-other");
        writeFile(dir.path() + "/-work-demo/s1.jsonl",
                  "{\"type\":\"user\",\"cwd\":\"/work/demo\",\"message\":{\"role\":\"user\",\"content\":\"Hello there\"}}\n"
                  "{\"type\":\"ai-title\",\"aiTitle\":\"Old title\"}\n"
                  "{\"type\":\"ai-title\",\"aiTitle\":\"Newest title\"}\n");
        writeFile(dir.path() + "/-work-other/s2.jsonl",
                  "{\"type\":\"user\",\"cwd\":\"/work/other\",\"message\":{\"role\":\"user\","
                  "\"content\":[{\"type\":\"text\",\"text\":\"<system-reminder>x</system-reminder>Add a feature\\nplease\"}]}}\n");
        writeFile(dir.path() + "/-work-other/empty.jsonl", "");
        QFile old(dir.path() + "/-work-demo/s1.jsonl");
        QVERIFY(old.open(QIODevice::ReadWrite));
        QVERIFY(old.setFileTime(QDateTime::currentDateTime().addSecs(-600), QFileDevice::FileModificationTime));
        old.close();

        Sessions s(dir.path());
        QCOMPARE(s.sessions().size(), 3);
        // The empty file and s2 were written at about the same time, so look
        // each one up by id rather than by position.
        const QVariantMap one = s.find("s1");
        QCOMPARE(one.value("title").toString(), QString("Newest title"));
        QCOMPARE(one.value("cwd").toString(), QString("/work/demo"));
        QCOMPARE(one.value("project").toString(), QString("demo"));
        QVERIFY(!one.value("live").toBool());
        QCOMPARE(one.value("file").toString(), dir.path() + "/-work-demo/s1.jsonl");

        const QVariantMap two = s.find("s2");
        QCOMPARE(two.value("title").toString(), QString("Add a feature"));
        QCOMPARE(two.value("project").toString(), QString("other"));
        QVERIFY(two.value("live").toBool());

        const QVariantMap empty = s.find("empty");
        QCOMPARE(empty.value("title").toString(), QString("Untitled chat"));
        QCOMPARE(empty.value("project").toString(), QString("-work-other"));

        QCOMPARE(s.sessions().last().toMap().value("id").toString(), QString("s1"));
        QVERIFY(s.find("nope").isEmpty());

        // A new chat shows up and changed() fires; a refresh with no change does not.
        QSignalSpy changed(&s, &Sessions::changed);
        s.refresh();
        QCOMPARE(changed.count(), 0);
        writeFile(dir.path() + "/-work-demo/s3.jsonl", "{\"type\":\"ai-title\",\"aiTitle\":\"Third\"}\n");
        s.refresh();
        QCOMPARE(changed.count(), 1);
        QCOMPARE(s.find("s3").value("title").toString(), QString("Third"));
    }

    void chatBuildsArguments() {
        Chat chat(nullptr, "/bin/true");
        QCOMPARE(chat.arguments("", "hi"),
                 (QStringList{"-p", "hi", "--output-format", "stream-json", "--verbose",
                              "--permission-mode", "auto"}));
        chat.setPermissionMode("plan");
        chat.setModel("opus");
        QCOMPARE(chat.arguments("sid", "hi"),
                 (QStringList{"-p", "hi", "--output-format", "stream-json", "--verbose",
                              "--permission-mode", "plan", "--resume", "sid", "--model", "opus"}));
    }

    void chatPassesEffort() {
        Chat chat(nullptr, "/bin/true");
        chat.setEffort("high");
        QVERIFY(chat.arguments("", "hi").join(' ').contains("--effort high"));
    }

    void graphBuildsNodesAndLinks() {
        QTemporaryDir dir;
        const QString file = dir.path() + "/g.jsonl";
        QByteArray log;
        log += userLine("first prompt") + "\n";
        log += workTool("r1", "Read", R"({"file_path":"/work/demo/src/a.txt"})");
        log += workTool("e1", "Edit", R"({"file_path":"/work/demo/src/a.txt","old_string":"x","new_string":"y"})");
        log += workTool("w1", "Write", R"({"file_path":"/work/demo/new.txt","content":"hi"})");
        log += userLine("second prompt") + "\n";
        log += workTool("r2", "Read", R"({"file_path":"/work/demo/src/a.txt"})");
        log += workTool("e2", "Edit", R"({"file_path":"/work/demo/src/a.txt","old_string":"y","new_string":"z"})");
        log += workTool("e3", "Edit", R"({"file_path":"/work/demo/src/a.txt","old_string":"z","new_string":"w"})");
        log += workTool("r3", "Read", R"({"file_path":"/work/demo/src/b.txt"})");
        log += workTool("r4", "Read", R"({"file_path":""})");
        writeFile(file, log);

        Transcript t;
        QSignalSpy work(&t, &Transcript::workChanged);
        t.load(file);
        QCOMPARE(work.count(), 1);

        const QVariantList nodes = t.graphNodes();
        QStringList ids;
        for (const QVariant &n : nodes)
            ids << n.toMap().value("id").toString();
        QCOMPARE(ids, (QStringList{"turn:1", "file:/work/demo/src/a.txt", "file:/work/demo/new.txt", "turn:2",
                                   "file:/work/demo/src/b.txt"}));

        const QVariantMap turn1 = nodes.at(0).toMap();
        QCOMPARE(turn1.value("kind").toString(), QString("turn"));
        QCOMPARE(turn1.value("label").toString(), QString("first prompt"));
        QCOMPARE(turn1.value("turn").toInt(), 1);
        QCOMPARE(turn1.value("row").toInt(), 0);
        QCOMPARE(turn1.value("weight").toInt(), 3);
        QCOMPARE(nodes.at(3).toMap().value("turn").toInt(), 2);
        QCOMPARE(nodes.at(3).toMap().value("weight").toInt(), 3);

        const QVariantMap a = nodes.at(1).toMap();
        QCOMPARE(a.value("kind").toString(), QString("file"));
        QCOMPARE(a.value("label").toString(), QString("a.txt"));
        QCOMPARE(a.value("dir").toString(), QString("src"));
        QCOMPARE(a.value("group").toString(), QString("src"));
        QCOMPARE(a.value("reads").toInt(), 2);
        QCOMPARE(a.value("edits").toInt(), 3);
        QVERIFY(!a.value("created").toBool());
        QCOMPARE(a.value("weight").toInt(), 4);
        QVERIFY(a.value("active").toBool()); // its newest calls have no result yet

        const QVariantMap created = nodes.at(2).toMap();
        QVERIFY(created.value("created").toBool());
        QCOMPARE(created.value("group").toString(), QString(""));
        QCOMPARE(created.value("edits").toInt(), 1);
        QCOMPARE(created.value("weight").toInt(), 1);
        QCOMPARE(nodes.at(4).toMap().value("reads").toInt(), 1);
        QCOMPARE(nodes.at(4).toMap().value("edits").toInt(), 0);

        const QVariantList links = t.graphLinks();
        QCOMPARE(links.size(), 6);
        const auto count = [&](const QString &from, const QString &to, const QString &action) {
            for (const QVariant &l : links) {
                const QVariantMap m = l.toMap();
                if (m.value("from") == from && m.value("to") == to && m.value("action") == action)
                    return m.value("count").toInt();
            }
            return -1;
        };
        QCOMPARE(count("turn:1", "file:/work/demo/src/a.txt", "read"), 1);
        QCOMPARE(count("turn:1", "file:/work/demo/src/a.txt", "edit"), 1);
        QCOMPARE(count("turn:1", "file:/work/demo/new.txt", "create"), 1);
        QCOMPARE(count("turn:2", "file:/work/demo/src/a.txt", "read"), 1);
        QCOMPARE(count("turn:2", "file:/work/demo/src/a.txt", "edit"), 2);
        QCOMPARE(count("turn:2", "file:/work/demo/src/b.txt", "read"), 1);

        // A live prompt starts a turn and is announced.
        t.consumeLine(userLine("third prompt"));
        QCOMPARE(t.graphNodes().size(), 6);
        QCOMPARE(t.graphNodes().last().toMap().value("label").toString(), QString("third prompt"));
    }

    void skillsUsedAreCounted() {
        QTemporaryDir dir;
        const QString file = dir.path() + "/s.jsonl";
        QByteArray log;
        log += userLine("go") + "\n";
        log += workTool("t1", "Skill", R"({"skill":"omarchy"})");
        log += workTool("t2", "Skill", R"({"skill":"omarchy","args":"theme"})");
        writeFile(file, log);
        Transcript t;
        t.load(file);
        QVariantList used = t.skillsUsed();
        QCOMPARE(used.size(), 1);
        QCOMPARE(used[0].toMap().value("name").toString(), QString("omarchy"));
        QCOMPARE(used[0].toMap().value("count").toInt(), 2);
        QCOMPARE(used[0].toMap().value("byYou").toBool(), false);
        const int row = used[0].toMap().value("row").toInt();
        QCOMPARE(t.get(row).value("tool").toString(), QString("Skill"));
        QCOMPARE(t.get(row).value("summary").toString(), QString("omarchy theme"));

        QSignalSpy work(&t, &Transcript::workChanged);
        t.consumeLine(R"({"type":"user","uuid":"u9","message":{"role":"user","content":"<command-name>/review</command-name>"}})");
        QVERIFY(work.count() >= 1);
        used = t.skillsUsed();
        QCOMPARE(used.size(), 2);
        QCOMPARE(used[1].toMap().value("name").toString(), QString("review"));
        QCOMPARE(used[1].toMap().value("byYou").toBool(), true);
    }
    void usageSumsAndLimits() {
        QTemporaryDir dir;
        const QString file = dir.path() + "/u.jsonl";
        QByteArray log;
        log += userLine("go") + "\n";
        log += usageLine("m1", "claude-opus-5-5", 10, 100, 1000, 5);
        log += usageLine("m1", "claude-opus-5-5", 10, 100, 1000, 5); // repeated id
        log += workTool("t1", "Bash", R"({"command":"ls"})");
        log += usageLine("m2", "claude-opus-5-5", 20, 200, 2000, 7);
        writeFile(file, log);

        Transcript t;
        QSignalSpy changed(&t, &Transcript::usageChanged);
        t.load(file);
        QCOMPARE(changed.count(), 1);
        QVariantMap u = t.usage();
        QCOMPARE(u.value("contextTokens").toInt(), 2220);
        QCOMPARE(u.value("inputTokens").toInt(), 1110 + 2220);
        QCOMPARE(u.value("outputTokens").toInt(), 12);
        QCOMPARE(u.value("model").toString(), QString("claude-opus-5-5"));
        QCOMPARE(u.value("contextLimit").toInt(), 200000);
        QCOMPARE(u.value("turns").toInt(), 1);

        t.consumeLine(usageLine("m3", "claude-opus-5-5[1m]", 1, 2, 3, 4).trimmed());
        QCOMPARE(changed.count(), 2);
        u = t.usage();
        QCOMPARE(u.value("contextTokens").toInt(), 6);
        QCOMPARE(u.value("contextLimit").toInt(), 1000000);
        QCOMPARE(u.value("outputTokens").toInt(), 16);

        t.load(QString());
        u = t.usage();
        QCOMPARE(u.value("contextTokens").toInt(), 0);
        QCOMPARE(u.value("model").toString(), QString(""));
        QCOMPARE(u.value("turns").toInt(), 0);
        QVERIFY(t.graphNodes().isEmpty());
    }

    void chatConsumesEvents() {
        Chat chat(nullptr, "/bin/true");
        QSignalSpy started(&chat, &Chat::sessionStarted);
        chat.consumeEvent(R"({"type":"system","subtype":"init","session_id":"sess-1"})");
        QCOMPARE(started.count(), 1);
        QCOMPARE(started.first().first().toString(), QString("sess-1"));

        chat.consumeEvent(R"({"type":"assistant","message":{"content":[{"type":"tool_use","name":"Edit","input":{"file_path":"/x/main.cpp"}}]}})");
        QCOMPARE(chat.status(), QString("Editing main.cpp"));
        chat.consumeEvent(R"({"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"git status\nmore"}}]}})");
        QCOMPARE(chat.status(), QString("Running git status"));
        chat.consumeEvent(R"({"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read","input":{"file_path":"/x/a.h"}}]}})");
        QCOMPARE(chat.status(), QString("Reading a.h"));
        chat.consumeEvent(R"({"type":"assistant","message":{"content":[{"type":"tool_use","name":"Grep","input":{"pattern":"foo"}}]}})");
        QCOMPARE(chat.status(), QString("Searching for foo"));
        chat.consumeEvent(R"({"type":"assistant","message":{"content":[{"type":"text","text":"hi"}]}})");
        QCOMPARE(chat.status(), QString("Writing a reply…"));

        chat.consumeEvent(R"({"type":"result","is_error":true,"result":"Bad things"})");
        QCOMPARE(chat.error(), QString("Bad things"));
    }

    void chatSendRunsFakeClaude() {
        QTemporaryDir dir;
        const QString script = dir.path() + "/claude";
        // Records its arguments and working directory, then speaks stream-json.
        writeFile(script,
                  "#!/bin/sh\n"
                  "echo \"$@\" > \"" + dir.path().toUtf8() + "/args.txt\"\n"
                  "pwd > \"" + dir.path().toUtf8() + "/pwd.txt\"\n"
                  "echo '{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"fake-1\"}'\n"
                  "echo '{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"ok\"}]}}'\n"
                  "echo '{\"type\":\"result\",\"is_error\":false,\"result\":\"done\"}'\n");
        QFile(script).setPermissions(QFile::permissions(script) | QFileDevice::ExeOwner);

        Chat chat(nullptr, script);
        QSignalSpy started(&chat, &Chat::sessionStarted);
        QSignalSpy finished(&chat, &Chat::finished);
        chat.send("resume-me", dir.path(), "hello");
        QVERIFY(chat.running());
        QTRY_COMPARE(finished.count(), 1);
        QVERIFY(finished.first().first().toBool());
        QVERIFY(!chat.running());
        QCOMPARE(chat.status(), QString());
        QVERIFY(chat.error().isEmpty());
        QCOMPARE(started.first().first().toString(), QString("fake-1"));
        QVERIFY(readFile(dir.path() + "/args.txt").contains("--resume resume-me"));
        QCOMPARE(QFileInfo(QString::fromUtf8(readFile(dir.path() + "/pwd.txt")).trimmed()).canonicalFilePath(),
                 QFileInfo(dir.path()).canonicalFilePath());
    }

    void chatSendReportsFailure() {
        QTemporaryDir dir;
        const QString script = dir.path() + "/claude";
        writeFile(script, "#!/bin/sh\necho 'it broke' >&2\nexit 3\n");
        QFile(script).setPermissions(QFile::permissions(script) | QFileDevice::ExeOwner);

        Chat chat(nullptr, script);
        QSignalSpy finished(&chat, &Chat::finished);
        chat.send("", dir.path(), "hello");
        QTRY_COMPARE(finished.count(), 1);
        QVERIFY(!finished.first().first().toBool());
        QCOMPARE(chat.error(), QString("it broke"));

        // A folder that is gone is an error, not a crash.
        chat.send("", dir.path() + "/missing", "hello");
        QVERIFY(!chat.running());
        QVERIFY(!chat.error().isEmpty());

        Chat none(nullptr, "/nonexistent/claude");
        QSignalSpy noneFinished(&none, &Chat::finished);
        none.send("", dir.path(), "hello");
        QTRY_COMPARE(noneFinished.count(), 1);
        QVERIFY(!none.error().isEmpty());
    }

    void chatQueuesMessagesWhileBusy() {
        QTemporaryDir dir;
        const QString script = dir.path() + "/claude";
        // Appends each prompt to a log, so the order of sends is visible.
        writeFile(script,
                  "#!/bin/sh\n"
                  "sleep 0.2\n"
                  "echo \"$2\" >> \"" + dir.path().toUtf8() + "/sent.txt\"\n"
                  "echo '{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"new-1\"}'\n"
                  "echo \"$@\" | grep -q -- '--resume new-1' && echo resumed >> \"" + dir.path().toUtf8() + "/sent.txt\"\n"
                  "echo '{\"type\":\"result\",\"is_error\":false}'\n");
        QFile(script).setPermissions(QFile::permissions(script) | QFileDevice::ExeOwner);

        Chat chat(nullptr, script);
        QSignalSpy finished(&chat, &Chat::finished);
        chat.send("", dir.path(), "first");
        chat.send("", dir.path(), "second");
        chat.send("", dir.path(), "   ");
        QCOMPARE(chat.queued(), QStringList{"second"});
        QTRY_COMPARE(finished.count(), 2);
        QVERIFY(chat.queued().isEmpty());
        // The queued message joins the chat the first one created.
        QCOMPARE(readFile(dir.path() + "/sent.txt"), QByteArray("first\nsecond\nresumed\n"));

        // A stop keeps the queue for the user to decide.
        chat.send("s", dir.path(), "third");
        chat.send("s", dir.path(), "fourth");
        chat.stop();
        QTRY_COMPARE(finished.count(), 3);
        QCOMPARE(chat.queued(), QStringList{"fourth"});
        chat.removeQueued(0);
        QVERIFY(chat.queued().isEmpty());

        // A message that cannot start comes back for the box.
        QSignalSpy failed(&chat, &Chat::sendFailed);
        chat.send("s", dir.path() + "/missing", "lost?");
        QCOMPARE(failed.count(), 1);
        QCOMPARE(failed.first().first().toString(), QString("lost?"));
    }

    void chatsRunSideBySide() {
        QTemporaryDir dir;
        const QString script = fakeSlowClaude(dir);
        Chats chats(nullptr, script);
        QSignalSpy started(&chats, &Chats::sessionStarted);

        chats.setCurrent("chat-a");
        chats.send("chat-a", dir.path(), "for a");
        QVERIFY(chats.running());

        // A new chat opened while chat-a works starts at once, on its own.
        chats.setCurrent("");
        chats.newChat();
        QVERIFY(!chats.running());
        chats.send("", dir.path(), "for new");
        QVERIFY(chats.running());
        QVERIFY(chats.queued().isEmpty());

        // Stopping it leaves chat-a working.
        QTRY_COMPARE(started.count(), 1);
        const QString fresh = started.first().first().toString();
        chats.stop();
        chats.setCurrent("chat-a");
        QVERIFY(chats.running());
        QTRY_VERIFY(!chats.running());

        // The new chat's message never went into chat-a.
        QVERIFY(fresh.startsWith("new-"));
        QCOMPARE(readFile(dir.path() + "/sent.txt"), QByteArray("for a in chat-a\n"));
    }

    // Issue #14: every way of sending into a chat that is open in a
    // terminal is refused, so no second copy starts; the words come back.
    void aChatOpenInATerminalIsNeverResumed() {
        QTemporaryDir dir;
        const QString script = fakeSlowClaude(dir);
        QSet<QString> inTerminal{"term"};
        Chats chats(nullptr, script);
        chats.setLiveCheck([&](const QString &id) { return inTerminal.contains(id); });
        QSignalSpy failed(&chats, &Chats::sendFailed);

        chats.setCurrent("term");
        chats.send("term", dir.path(), "reply");
        QVERIFY(!chats.running());
        QCOMPARE(failed.count(), 1);
        QCOMPARE(failed.first().first().toString(), QString("reply"));
        QCOMPARE(chats.error(), Chat::openInTerminalError());
        // Tell it now and the board's steer take the same road.
        chats.steer("term", dir.path(), "change course");
        QVERIFY(!chats.running());
        QCOMPARE(failed.count(), 2);

        // A chat that is not on screen keeps the words in its queue.
        chats.setCurrent("other");
        chats.send("term", dir.path(), "from the board");
        QVERIFY(chats.runningIds().isEmpty());
        chats.setCurrent("term");
        QCOMPARE(chats.queued(), QStringList{"from the board"});

        // New chats (the fleet too) are never blocked: they resume nothing.
        QCOMPARE(chats.startMany(dir.path(), {"one"}), 1);

        // Once the terminal closes, the queued words go through as usual.
        QTRY_VERIFY(chats.runningIds().isEmpty());
        inTerminal.clear();
        chats.sendQueued();
        QVERIFY(chats.running());
        QTRY_VERIFY(!chats.running());
        QVERIFY(readFile(dir.path() + "/sent.txt").contains("from the board in term"));
        QVERIFY(!readFile(dir.path() + "/sent.txt").contains("reply in term"));
    }

    // A queued message waiting behind a running reply is checked again
    // when its turn comes: a terminal may have opened the chat meanwhile.
    void aQueuedMessageWaitsWhenATerminalOpensTheChat() {
        QTemporaryDir dir;
        bool inTerminal = false;
        Chat chat(nullptr, fakeSlowClaude(dir));
        chat.setLiveCheck([&](const QString &) { return inTerminal; });
        QSignalSpy failed(&chat, &Chat::sendFailed);
        chat.send("chat-a", dir.path(), "first");
        chat.send("chat-a", dir.path(), "second");
        QVERIFY(chat.running());
        inTerminal = true;
        QTRY_COMPARE(failed.count(), 1);
        QVERIFY(!chat.running());
        QCOMPARE(readFile(dir.path() + "/sent.txt"), QByteArray("first in chat-a\n"));
    }

    void chatsKeepANewChatTogether() {
        QTemporaryDir dir;
        const QString script = fakeSlowClaude(dir);
        Chats chats(nullptr, script);
        QSignalSpy started(&chats, &Chats::sessionStarted);

        // A second message typed before the new chat has its id joins it.
        chats.send("", dir.path(), "first");
        chats.send("", dir.path(), "second");
        QCOMPARE(chats.queued(), QStringList{"second"});
        QTRY_COMPARE(started.count(), 1);
        const QByteArray id = started.first().first().toString().toUtf8();
        QTRY_VERIFY(chats.queued().isEmpty() && !chats.running());

        // A new chat left while it starts doesn't pull the window back.
        chats.newChat();
        chats.send("", dir.path(), "left behind");
        chats.newChat();
        QVERIFY(!chats.running());
        QTest::qWait(600);
        QCOMPARE(started.count(), 1);

        QVERIFY(readFile(dir.path() + "/sent.txt").startsWith("first in " + id + "\nsecond in " + id + "\n"));
    }

    void aFleetStartsSeveralChatsAtOnce() {
        QTemporaryDir dir;
        Chats chats(nullptr, fakeSlowClaude(dir));
        QSignalSpy started(&chats, &Chats::sessionStarted);
        QSignalSpy ids(&chats, &Chats::runningIdsChanged);
        // Blank ones are skipped, and four is one too many.
        QCOMPARE(chats.startMany(dir.path(), {"fix the header", " ", "write tests", "update docs", "one more"}), 3);
        // They run on their own: the window's new chat is untouched.
        QVERIFY(!chats.running());
        QTRY_COMPARE(chats.runningIds().size(), 3);
        QTest::qWait(300);
        QCOMPARE(started.count(), 0);
        QTRY_VERIFY(chats.runningIds().isEmpty());
        const QByteArray sent = readFile(dir.path() + "/sent.txt");
        for (const char *p : {"fix the header in new-", "write tests in new-", "update docs in new-"})
            QVERIFY2(sent.contains(p), p);
        QVERIFY(!sent.contains("one more"));
    }

    void steeringStopsTheReplyAndSendsTheNewWordsFirst() {
        QTemporaryDir dir;
        const QString script = fakeSlowClaude(dir);
        Chats chats(nullptr, script);
        QSignalSpy ids(&chats, &Chats::runningIdsChanged);
        chats.setCurrent("chat-a");
        chats.send("chat-a", dir.path(), "write the long version");
        chats.send("chat-a", dir.path(), "queued earlier");
        QVERIFY(chats.runningIds().contains("chat-a"));
        QVERIFY(ids.count() > 0);

        // From the board: change course while it works.
        chats.steer("chat-a", dir.path(), "make it short instead");
        QTRY_VERIFY(!chats.running() && chats.queued().isEmpty());
        QVERIFY(chats.runningIds().isEmpty());
        // The stopped reply never finished; the new words went first, then
        // what was already waiting.
        QCOMPARE(readFile(dir.path() + "/sent.txt"),
                 QByteArray("make it short instead in chat-a\nqueued earlier in chat-a\n"));
    }

    void stopSessionStopsAChatThatIsNotOpen() {
        QTemporaryDir dir;
        Chats chats(nullptr, fakeSlowClaude(dir));
        chats.setCurrent("chat-a");
        chats.send("chat-a", dir.path(), "work");
        chats.setCurrent("chat-b");
        chats.stopSession("chat-a");
        QTRY_VERIFY(chats.runningIds().isEmpty());
        QTest::qWait(400);
        QCOMPARE(readFile(dir.path() + "/sent.txt"), QByteArray());
    }

// moc stumbles over the quote-heavy raw strings below and then misses the
// whole class, and it has no use for plain helpers, so it skips them.
#ifndef Q_MOC_RUN
private:
    static void writeFile(const QString &path, const QByteArray &contents) {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        file.write(contents);
    }
    static void appendFile(const QString &path, const QByteArray &contents) {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Append));
        file.write(contents);
    }
    // A claude that takes a moment, makes up an id for a new chat, and logs
    // each message with the chat it went into.
    static QString fakeSlowClaude(const QTemporaryDir &dir) {
        const QString script = dir.path() + "/claude";
        writeFile(script,
                  "#!/bin/sh\n"
                  "id=new-$$\n"
                  "while [ $# -gt 0 ]; do\n"
                  "  case $1 in -p) text=$2 ;; --resume) id=$2 ;; esac\n"
                  "  shift\n"
                  "done\n"
                  "echo '{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"'$id'\"}'\n"
                  "sleep 0.3\n"
                  "echo \"$text in $id\" >> \"" + dir.path().toUtf8() + "/sent.txt\"\n"
                  "echo '{\"type\":\"result\",\"is_error\":false}'\n");
        QFile(script).setPermissions(QFile::permissions(script) | QFileDevice::ExeOwner);
        return script;
    }
    static QByteArray readFile(const QString &path) {
        QFile file(path);
        return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
    }
    static QByteArray userLine(const QString &text) {
        return "{\"type\":\"user\",\"uuid\":\"u-" + text.toUtf8() +
               "\",\"timestamp\":\"2026-01-02T03:04:05.000Z\",\"cwd\":\"/work/demo\","
               "\"message\":{\"role\":\"user\",\"content\":\"" + text.toUtf8() + "\"}}";
    }
    // Work-log helpers: one finished log line (with newline) from a body.
    static QByteArray workLine(const QByteArray &body) {
        return "{" + body + R"(,"timestamp":"2026-01-02T03:04:05.000Z","cwd":"/work/demo"})" + "\n";
    }
    static QByteArray workTool(const QByteArray &id, const QByteArray &name, const QByteArray &input) {
        return workLine(R"("type":"assistant","uuid":"x)" + id + R"(","message":{"content":[{"type":"tool_use","id":")" + id +
                        R"(","name":")" + name + R"(","input":)" + input + "}]}");
    }
    static QByteArray workResult(const QByteArray &id, bool error) {
        return workLine(R"("type":"user","uuid":"r)" + id + R"(","message":{"content":[{"type":"tool_result","tool_use_id":")" + id +
                        "\"" + (error ? R"(,"is_error":true)" : "") + R"(,"content":"ok"}]})");
    }
    static QByteArray usageLine(const QByteArray &id, const QByteArray &model, int in, int cacheRead, int cacheNew, int out) {
        return workLine(R"("type":"assistant","uuid":"u)" + id + R"(","message":{"id":")" + id + R"(","model":")" + model +
                        R"(","content":[{"type":"text","text":"ok"}],"usage":{"input_tokens":)" + QByteArray::number(in) +
                        R"(,"cache_read_input_tokens":)" + QByteArray::number(cacheRead) +
                        R"(,"cache_creation_input_tokens":)" + QByteArray::number(cacheNew) +
                        R"(,"output_tokens":)" + QByteArray::number(out) + "}}");
    }
    static QByteArray sampleLog() {
        const char *common = "\"timestamp\":\"2026-01-02T03:04:05.000Z\",\"cwd\":\"/work/demo\",\"sessionId\":\"abc-123\"";
        QByteArray log;
        const auto add = [&](const QByteArray &body) { log += "{" + body + "," + common + "}\n"; };
        add(R"("type":"file-history-snapshot")");
        add(R"("type":"user","uuid":"u1","message":{"role":"user","content":"<system-reminder>secret</system-reminder>Please fix it"})");
        add(R"("type":"assistant","uuid":"a1","message":{"id":"m1","content":[{"type":"thinking","thinking":"hmm"}]})");
        add(R"("type":"assistant","uuid":"a2","message":{"id":"m1","content":[{"type":"text","text":"On it."}]})");
        add(R"("type":"assistant","uuid":"a3","message":{"id":"m1","content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"/work/demo/a.txt","old_string":"old line","new_string":"new line"}}]})");
        add(R"("type":"user","uuid":"u2","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"File updated"}]})");
        add(R"("type":"assistant","uuid":"a4","message":{"id":"m2","content":[{"type":"tool_use","id":"t2","name":"Bash","input":{"command":"make test\nmore","description":"Run tests"}}]})");
        add(R"("type":"user","uuid":"u3","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t2","is_error":true,"content":[{"type":"text","text":"boom"},{"type":"text","text":"line two"}]}]})");
        add(R"("type":"assistant","uuid":"a5","isSidechain":true,"message":{"id":"m3","content":[{"type":"text","text":"sub-agent chatter"}]})");
        add(R"("type":"user","uuid":"u4","isMeta":true,"message":{"role":"user","content":"meta text"})");
        add(R"("type":"assistant","uuid":"a6","message":{"id":"m4","content":[{"type":"tool_use","id":"t3","name":"Write","input":{"file_path":"/work/demo/b.txt","content":"hello"}}]})");
        add(R"("type":"user","uuid":"u5","message":{"role":"user","content":"<command-name>/compact</command-name><command-args></command-args>"})");
        add(R"("type":"user","uuid":"u6","message":{"role":"user","content":"<local-command-stdout>ignored</local-command-stdout>"})");
        add(R"("type":"user","uuid":"u7","message":{"role":"user","content":"Thanks"})");
        add(R"("type":"ai-title","aiTitle":"Fix the demo")");
        return log;
    }
#endif
};
