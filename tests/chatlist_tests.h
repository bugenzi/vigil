#pragma once

#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

#include "chatlist.h"
#include "theme.h"

// The sidebar's chat list: order, folding, and the project's monogram and
// colour.
class ChatListTests : public QObject {
    Q_OBJECT

    static constexpr qint64 kNow = 1'800'000'000'000;
    static constexpr qint64 kHour = 3600 * 1000;

    static QVariantMap chat(const QString &id, const QString &project, const QString &state, qint64 ageMs,
                            bool unread = false) {
        return {{"id", id},
                {"file", "/logs/" + id + ".jsonl"},
                {"cwd", "/work/" + project},
                {"project", project},
                {"title", "Chat " + id},
                {"state", state},
                {"unread", unread},
                {"updatedMs", kNow - ageMs}};
    }

    static ChatList::Options options() {
        ChatList::Options o;
        o.now = kNow;
        return o;
    }

    // "kind:id" for every row, top to bottom, to compare whole layouts.
    static QStringList shape(const QVariantList &rows) {
        QStringList out;
        for (const QVariant &v : rows) {
            const QVariantMap r = v.toMap();
            const QString kind = r.value("kind").toString();
            out << (kind == "chat" || kind == "agent" ? r.value("id").toString()
                                                      : kind + ":" + r.value("project").toString());
        }
        return out;
    }

    static QVariantMap rowWithId(const QVariantList &rows, const QString &id) {
        for (const QVariant &v : rows)
            if (v.toMap().value("id").toString() == id)
                return v.toMap();
        return {};
    }

private slots:
    void monogramsAreShortAndStable() {
        QCOMPARE(ChatList::monogram("vigil"), QString("V"));
        QCOMPARE(ChatList::monogram("shop-app"), QString("SA"));
        QCOMPARE(ChatList::monogram("api_server_v2"), QString("AS"));
        QCOMPARE(ChatList::monogram("myBlog"), QString("MB"));
        QCOMPARE(ChatList::monogram("home lab"), QString("HL"));
        QCOMPARE(ChatList::monogram("2048"), QString("2"));
        QCOMPARE(ChatList::monogram(".dotfiles"), QString("D"));
        QCOMPARE(ChatList::monogram("ÉCOLE"), QString("É"));
        QCOMPARE(ChatList::monogram("---"), QString("?"));
        QCOMPARE(ChatList::monogram(""), QString("?"));
    }

    void hueIsStableAcrossRuns() {
        // Fixed numbers: the same project keeps its colour on every run and
        // every machine (qHash is seeded per process, FNV-1a is not).
        QCOMPARE(ChatList::hue(""), int(2166136261u & 0x7fffffff));
        QCOMPARE(ChatList::hue("a"), int(0xe40c292cu & 0x7fffffff));
        QCOMPARE(ChatList::hue("/work/shop-app"), ChatList::hue("/work/shop-app"));
        QVERIFY(ChatList::hue("/work/shop-app") != ChatList::hue("/work/blog"));
        QVERIFY(ChatList::hue("/work/shop-app") >= 0);
        QCOMPARE(ChatList::groupKey("/work/x", "x"), QString("/work/x"));
        QCOMPARE(ChatList::groupKey("", "x"), QString("x"));
    }

    void viewMatchesTheQmlRules() {
        const QVariantMap done = chat("a", "p", "done", 0);
        QCOMPARE(ChatList::view(done, {}, {}), QString("done"));
        QCOMPARE(ChatList::view(chat("a", "p", "done", 0, true), {}, {}), QString("yourturn"));
        QCOMPARE(ChatList::view(chat("a", "p", "waiting", 0), {}, {}), QString("waiting"));
        QCOMPARE(ChatList::view(done, {}, {"a"}), QString("waiting"));
        QCOMPARE(ChatList::view(chat("a", "p", "waiting", 0), {"a"}, {}), QString("working"));
        QCOMPARE(ChatList::view(chat("a", "p", "", 0), {}, {}), QString("idle"));
    }

    void projectsNeedingYouComeFirst() {
        const QVariantList sessions{
            chat("b1", "blog", "done", 1 * kHour),           // newest project, nothing to do
            chat("s1", "shop", "working", 3 * kHour),
            chat("a1", "api", "done", 5 * kHour, true),      // your turn
            chat("s2", "shop", "done", 2 * kHour),
        };
        const QVariantList rows = ChatList::layout(sessions, options());
        QCOMPARE(shape(rows), QStringList({"project:api", "a1", "project:shop", "s1", "s2", "project:blog", "b1"}));
    }

    void insideAGroupNeedsYouThenWorkingThenNewest() {
        const QVariantList sessions{
            chat("old", "p", "done", 5 * kHour),
            chat("new", "p", "done", 1 * kHour),
            chat("work", "p", "working", 9 * kHour),
            chat("ask", "p", "waiting", 20 * kHour),
            chat("idle", "p", "idle", 2 * kHour),
        };
        const QVariantList rows = ChatList::layout(sessions, options());
        QCOMPARE(shape(rows), QStringList({"project:p", "ask", "work", "new", "idle", "old"}));
        const QVariantMap header = rows.first().toMap();
        QCOMPARE(header.value("needCount").toInt(), 1);
        QCOMPARE(header.value("workCount").toInt(), 1);
        QCOMPARE(header.value("chatCount").toInt(), 5);
        QCOMPARE(header.value("monogram").toString(), QString("P"));
        QCOMPARE(header.value("hue").toInt(), ChatList::hue("/work/p"));
    }

    void oldChatsFoldIntoEarlier() {
        const QVariantList sessions{
            chat("today", "p", "done", 1 * kHour),
            chat("old1", "p", "idle", 50 * kHour),
            chat("old2", "p", "idle", 80 * kHour),
            chat("oldTurn", "p", "done", 90 * kHour, true),  // still your turn: never folds
        };
        ChatList::Options o = options();
        QVariantList rows = ChatList::layout(sessions, o);
        QCOMPARE(shape(rows), QStringList({"project:p", "oldTurn", "today", "earlier:p"}));
        QCOMPARE(rows.last().toMap().value("earlierCount").toInt(), 2);
        QCOMPARE(rows.first().toMap().value("earlierCount").toInt(), 2);

        // Opened, the old ones follow the line, marked as folded.
        o.openEarlier.insert("/work/p");
        rows = ChatList::layout(sessions, o);
        QCOMPARE(shape(rows), QStringList({"project:p", "oldTurn", "today", "earlier:p", "old1", "old2"}));
        QVERIFY(rowWithId(rows, "old1").value("folded").toBool());
        QVERIFY(!rowWithId(rows, "today").value("folded").toBool());

        // The open chat stays in view even when old.
        o.openEarlier.clear();
        o.current = "/logs/old2.jsonl";
        rows = ChatList::layout(sessions, o);
        QCOMPARE(shape(rows), QStringList({"project:p", "oldTurn", "today", "old2", "earlier:p"}));
    }

    void aGroupWithOnlyOldChatsShowsJustTheFold() {
        const QVariantList sessions{chat("x", "p", "idle", 100 * kHour)};
        QCOMPARE(shape(ChatList::layout(sessions, options())), QStringList({"project:p", "earlier:p"}));
    }

    void collapsedGroupsKeepTheirHeaderAndTheOpenChat() {
        const QVariantList sessions{
            chat("a", "p", "done", 1 * kHour),
            chat("b", "p", "done", 2 * kHour),
            chat("c", "q", "done", 3 * kHour),
        };
        ChatList::Options o = options();
        o.collapsed.insert("/work/p");
        QVariantList rows = ChatList::layout(sessions, o);
        QCOMPARE(shape(rows), QStringList({"project:p", "project:q", "c"}));
        QVERIFY(rows.first().toMap().value("collapsed").toBool());
        QCOMPARE(rows.first().toMap().value("chatCount").toInt(), 2);

        o.current = "/logs/b.jsonl";
        rows = ChatList::layout(sessions, o);
        QCOMPARE(shape(rows), QStringList({"project:p", "b", "project:q", "c"}));
    }

    void searchShowsEveryMatchUnfolded() {
        const QVariantList sessions{
            chat("a", "shop", "done", 1 * kHour),
            chat("b", "shop", "idle", 100 * kHour),
            chat("c", "blog", "done", 2 * kHour),
        };
        ChatList::Options o = options();
        o.collapsed.insert("/work/shop");
        o.query = "  SHOP ";
        QCOMPARE(shape(ChatList::layout(sessions, o)), QStringList({"project:shop", "a", "b"}));
        o.query = "blog chat";
        QCOMPARE(shape(ChatList::layout(sessions, o)), QStringList({"project:blog", "c"}));
        o.query = "nothing";
        QVERIFY(ChatList::layout(sessions, o).isEmpty());
    }

    void workingChatsCarryTheirLastSteps() {
        QVariantMap s = chat("w", "p", "working", 0);
        s["doing"] = "Editing Checkout.tsx";
        s["recent"] = QStringList{"t1\tReading a", "t2\tReading b", "t3\tReading c",
                                  "t4\tReading d", "t5\tReading e", "t6\tEditing Checkout.tsx"};
        s["recentTools"] = QStringList{"Read", "Read", "Read", "Read", "Grep", "Edit"};
        const QVariantMap row = rowWithId(ChatList::layout({s}, options()), "w");
        QCOMPARE(row.value("stepKinds").toString(), QString("read,read,read,read,edit"));
        QCOMPARE(row.value("doing").toString(), QString("Editing Checkout.tsx"));
        QCOMPARE(row.value("steps").toInt(), 5);
        QCOMPARE(row.value("stepKey").toString(), QString("t6"));
        QCOMPARE(row.value("stepWords").toString(),
                 QString("Reading b\nReading c\nReading d\nReading e\nEditing Checkout.tsx"));

        // Done chats show no steps.
        s["state"] = "done";
        QCOMPARE(rowWithId(ChatList::layout({s}, options()), "w").value("steps").toInt(), 0);
    }

    void everyRowHasTheSameKeys() {
        QVariantMap s = chat("a", "p", "done", 1 * kHour);
        s["agents"] = QVariantList{QVariantMap{{"id", "x"}, {"file", "/logs/x.jsonl"}, {"title", "Helper"},
                                               {"live", true}, {"finished", false}, {"model", "haiku"}}};
        const QVariantList rows = ChatList::layout({s, chat("old", "p", "idle", 100 * kHour)}, options());
        QCOMPARE(shape(rows), QStringList({"project:p", "a", "agent:x", "earlier:p"}));
        const QStringList keys = rows.first().toMap().keys();
        for (const QVariant &r : rows)
            QCOMPARE(r.toMap().keys(), keys);
        const QVariantMap agent = rowWithId(rows, "agent:x");
        QCOMPARE(agent.value("depth").toInt(), 1);
        QCOMPARE(agent.value("view").toString(), QString("working"));
        QCOMPARE(rowWithId(rows, "a").value("agentsLive").toInt(), 1);

        // Helpers closed by hand stay closed.
        ChatList::Options o = options();
        o.agentToggles.insert("a", false);
        QCOMPARE(shape(ChatList::layout({s}, o)), QStringList({"project:p", "a"}));
    }

    void rowsFromQmlOptions() {
        ChatList list;
        const QVariantList sessions{chat("a", "p", "done", 1 * kHour), chat("b", "p", "done", 2 * kHour)};
        const QVariantList rows = list.rows(sessions, {{"running", QVariantList{"b"}},
                                                       {"now", double(kNow)},
                                                       {"collapsed", QVariantList{}}});
        QCOMPARE(shape(rows), QStringList({"project:p", "b", "a"}));
    }

    void paletteComesFromTheThemeAndReads() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        const QString path = dir.path() + "/theme/colors.toml";
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        // Blue twice (the bright one repeats it), a green too dark to read,
        // and yellow, which means "needs you" and is never a project colour.
        f.write("background = \"#101315\"\nblue = \"#7AA2F7\"\nbright_blue = \"#7aa2f7\"\n"
                "green = \"#1a1d1f\"\nmagenta = \"#bb9af7\"\ncyan = \"#7dcfff\"\nred = \"#f7768e\"\n"
                "yellow = \"#e0af68\"\n");
        f.close();
        QCOMPARE(Theme::readPalette(path), QStringList({"#7aa2f7", "#bb9af7", "#7dcfff", "#f7768e"}));
        Theme theme(dir.path());
        QCOMPARE(theme.palette().size(), 4);
    }

    void paletteFallsBackWhenTheThemeHasTooFew() {
        QTemporaryDir dir;
        QCOMPARE(Theme::readPalette(dir.path() + "/missing.toml").size(), 6);
        QVERIFY(Theme::contrast("#000000", "#ffffff") > 20.9);
        QCOMPARE(Theme::contrast("#123456", "#123456"), 1.0);
    }
};
