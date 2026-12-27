#pragma once

#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "usage.h"

// Usage: read from the logs, each reply once, by day, project, chat and model.
class UsageTests : public QObject {
    Q_OBJECT

    static QByteArray reply(const QString &id, const QDateTime &at, const QString &model, int in, int out,
                            int cacheRead = 0, int cacheWrite = 0, const QString &cwd = "/work/shop") {
        const QJsonObject usage{{"input_tokens", in}, {"output_tokens", out},
                                {"cache_read_input_tokens", cacheRead}, {"cache_creation_input_tokens", cacheWrite}};
        const QJsonObject line{{"type", "assistant"},
                               {"cwd", cwd},
                               {"timestamp", at.toUTC().toString(Qt::ISODateWithMs)},
                               {"message", QJsonObject{{"id", id}, {"model", model}, {"usage", usage}}}};
        return QJsonDocument(line).toJson(QJsonDocument::Compact) + "\n";
    }
    static void write(const QString &path, const QByteArray &data) {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(data);
    }

private slots:
    void countsEachReplyOnceByDayProjectChatAndModel() {
        QTemporaryDir dir;
        const QDate today = QDate::currentDate();
        const QDateTime noon(today, QTime(12, 0));
        const QDateTime yesterday = noon.addDays(-1);
        const QDateTime lastMonth = noon.addDays(-30);
        // A reply written on two lines (one per part) counts once; a user
        // line and a line without usage count not at all.
        write(dir.path() + "/-work-shop/aaa.jsonl",
              reply("m1", noon, "claude-opus-5-5", 10, 100, 1000, 50)
              + reply("m1", noon, "claude-opus-5-5", 10, 100, 1000, 50)
              + "{\"type\":\"user\",\"cwd\":\"/work/shop\",\"message\":{\"content\":\"hi\"}}\n"
              + reply("m2", yesterday, "claude-haiku-4-5", 5, 20)
              + reply("m0", lastMonth, "claude-opus-5-5", 999, 999));
        // A helper agent counts for the chat that started it.
        write(dir.path() + "/-work-shop/aaa/subagents/agent-x.jsonl",
              reply("m3", noon, "claude-haiku-4-5", 1, 2));
        // Another project, and the same reply again in a resumed log.
        write(dir.path() + "/-work-blog/bbb.jsonl",
              reply("m4", noon, "claude-opus-5-5", 3, 300, 0, 0, "/work/blog")
              + reply("m1", noon, "claude-opus-5-5", 10, 100, 1000, 50, "/work/blog"));

        const QVariantMap r = Usage::scan(dir.path(), today);
        const QVariantMap t = r.value("today").toMap();
        QCOMPARE(t.value("input").toLongLong(), 14);
        QCOMPARE(t.value("output").toLongLong(), 402);
        QCOMPARE(t.value("cacheRead").toLongLong(), 1000);
        QCOMPARE(t.value("cacheWrite").toLongLong(), 50);
        QCOMPARE(t.value("replies").toLongLong(), 3);
        const QVariantMap w = r.value("week").toMap();
        QCOMPARE(w.value("output").toLongLong(), 422);
        QCOMPARE(w.value("replies").toLongLong(), 4);

        const QVariantList days = r.value("days").toList();
        QCOMPARE(days.size(), 7);
        QCOMPARE(days.last().toMap().value("date").toString(), today.toString(Qt::ISODate));
        QCOMPARE(days.last().toMap().value("output").toLongLong(), 402);
        QCOMPARE(days.at(5).toMap().value("output").toLongLong(), 20);
        QCOMPARE(days.first().toMap().value("output").toLongLong(), 0);

        const QVariantList projects = r.value("projects").toList();
        QCOMPARE(projects.size(), 2);
        QCOMPARE(projects.first().toMap().value("project").toString(), QString("blog"));
        QCOMPARE(projects.first().toMap().value("cwd").toString(), QString("/work/blog"));
        // m1 counts where it is first met (logs are read in name order).
        QCOMPARE(projects.first().toMap().value("output").toLongLong(), 400);
        QCOMPARE(projects.at(1).toMap().value("output").toLongLong(), 22);

        const QVariantList chats = r.value("chats").toList();
        QCOMPARE(chats.size(), 2);
        QCOMPARE(chats.at(1).toMap().value("id").toString(), QString("aaa"));
        QCOMPARE(chats.at(1).toMap().value("replies").toLongLong(), 2);
        QCOMPARE(chats.at(1).toMap().value("project").toString(), QString("shop"));

        const QVariantList models = r.value("models").toList();
        QCOMPARE(models.size(), 2);
        QCOMPARE(models.first().toMap().value("model").toString(), QString("claude-opus-5-5"));
        QCOMPARE(models.first().toMap().value("output").toLongLong(), 400);
        QCOMPARE(models.at(1).toMap().value("output").toLongLong(), 22);
        QCOMPARE(r.value("files").toInt(), 3);
    }

    void noLogsIsAnEmptyWeek() {
        QTemporaryDir dir;
        const QVariantMap r = Usage::scan(dir.path() + "/missing", QDate::currentDate());
        QCOMPARE(r.value("week").toMap().value("replies").toLongLong(), 0);
        QCOMPARE(r.value("days").toList().size(), 7);
        QVERIFY(r.value("projects").toList().isEmpty());
    }

    void refreshRunsInTheBackground() {
        QTemporaryDir dir;
        write(dir.path() + "/-p/c.jsonl", reply("m9", QDateTime::currentDateTime(), "claude-opus-5-5", 1, 7));
        Usage usage(dir.path());
        QSignalSpy spy(&usage, &Usage::changed);
        usage.refresh();
        QVERIFY(usage.busy());
        QTRY_VERIFY(!usage.busy());
        QCOMPARE(usage.report().value("today").toMap().value("output").toLongLong(), 7);
    }
};
