#pragma once

#include <QColor>
#include <QDir>
#include <QSet>
#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

#include "ink.h"
#include "theme.h"

// A little colour: kinds of steps, the tokenizer, commands, ids, and the
// theme colours they use.
class InkTests : public QObject {
    Q_OBJECT

    // "role:text" for each piece, to compare tokenizer output at a glance.
    static QStringList pieces(const QList<Ink::Token> &tokens) {
        QStringList out;
        for (const Ink::Token &t : tokens)
            if (!t.role.isEmpty())
                out << t.role + ":" + t.text;
        return out;
    }
    static QString joined(const QList<Ink::Token> &tokens) {
        QString s;
        for (const Ink::Token &t : tokens)
            s += t.text;
        return s;
    }

private slots:
    void toolsHaveAKindAWordAndAShape() {
        QCOMPARE(Ink::kindOf("Bash"), QString("run"));
        QCOMPARE(Ink::kindOf("Edit"), QString("edit"));
        QCOMPARE(Ink::kindOf("Write"), QString("edit"));
        QCOMPARE(Ink::kindOf("Grep"), QString("read"));
        QCOMPARE(Ink::kindOf("Glob"), QString("read"));
        QCOMPARE(Ink::kindOf("Agent"), QString("agent"));
        QCOMPARE(Ink::kindOf("SendMessage"), QString("agent"));
        QCOMPARE(Ink::kindOf("TaskOutput"), QString("agent"));
        QCOMPARE(Ink::kindOf("WebFetch"), QString("web"));
        QCOMPARE(Ink::kindOf("Skill"), QString("skill"));
        QCOMPARE(Ink::kindOf("TodoWrite"), QString("other"));
        QCOMPARE(Ink::wordFor("Bash"), QString("Run"));
        QCOMPARE(Ink::wordFor("Grep"), QString("Search"));
        QCOMPARE(Ink::wordFor("SendMessage"), QString("Message"));
        QCOMPARE(Ink::wordFor("mcp__github__create_issue"), QString("create_issue"));
        QCOMPARE(Ink::glyphFor("run"), QString("$"));
        for (const char *k : {"run", "edit", "read", "agent", "web", "skill", "other"})
            QVERIFY(!Ink::glyphFor(k).isEmpty());
    }

    void idsAreFound() {
        const QVariantList parts = Ink::splitIds("to a3f9c2e71b04d8e5: check 4e1d2b9 and toolu_01AbCdEf now");
        QStringList ids, plain;
        for (const QVariant &v : parts)
            (v.toMap().value("id").toBool() ? ids : plain) << v.toMap().value("text").toString();
        QCOMPARE(ids, QStringList({"a3f9c2e71b04d8e5", "4e1d2b9", "toolu_01AbCdEf"}));
        QCOMPARE(plain.join(""), QString("to : check  and  now"));
        // Words and plain numbers are not ids; a uuid is.
        QCOMPARE(Ink::splitIds("accede 1234567 deadbeef").size(), 1);
        QCOMPARE(Ink::splitIds("aaaaaaaa-1111-4000-8000-00000000000a").first().toMap().value("id").toBool(), true);
    }

    void tokenizerColoursFourRoles() {
        QCOMPARE(pieces(Ink::tokens("const n = 42; // why\nlet s = 'a\\'b';", "ts")),
                 QStringList({"keyword:const", "number:42", "comment:// why", "keyword:let", "string:'a\\'b'"}));
        QCOMPARE(pieces(Ink::tokens("def f(x):\n    \"\"\"Doc\nstring\"\"\"\n    return None  # done", "python")),
                 QStringList({"keyword:def", "string:\"\"\"Doc\nstring\"\"\"", "keyword:return", "keyword:None",
                              "comment:# done"}));
        QCOMPARE(pieces(Ink::tokens("# start\nnpm run dev & echo \"$HOME\" # note\ncurl a#b", "sh")),
                 QStringList({"comment:# start", "string:\"$HOME\"", "comment:# note"}));
        QCOMPARE(pieces(Ink::tokens("#include <x.h>\nint v2 = 0x1F; /* a\nb */", "cpp")),
                 QStringList({"keyword:#include", "keyword:int", "number:0x1F", "comment:/* a\nb */"}));
        QCOMPARE(pieces(Ink::tokens("{\"ok\": true, \"n\": 1.5}", "json")),
                 QStringList({"string:\"ok\"", "keyword:true", "string:\"n\"", "number:1.5"}));
        QCOMPARE(pieces(Ink::tokens("Item {\n    property int size: 3\n}", "qml")),
                 QStringList({"keyword:property", "number:3"}));
        QCOMPARE(pieces(Ink::tokens("# Title\nUse `make` here.\n> quoted", "md")),
                 QStringList({"keyword:# Title\n", "string:`make`", "comment:> quoted"}));
        // A word with digits is not a number, and pieces always join back.
        QVERIFY(pieces(Ink::tokens("v2 x1", "js")).isEmpty());
        const QString code = "if (a) { return \"x\" } // end\n";
        QCOMPARE(joined(Ink::tokens(code, "js")), code);
        // Unknown languages stay plain.
        QVERIFY(!Ink::knows("cobol"));
        QVERIFY(Ink::knows("TSX"));
        QVERIFY(pieces(Ink::tokens("const x = 1", "cobol")).isEmpty());
        // An unclosed string or comment runs to its end without hanging.
        QCOMPARE(joined(Ink::tokens("x = 'open\ny /* never", "js")), QString("x = 'open\ny /* never"));
    }

    void highlightIsSafeRichText() {
        const QString html = Ink::highlight("a < b && c // <b>", "js", {{"comment", "#777777"}});
        QVERIFY(html.contains("a &lt; b &amp;&amp; c"));
        QVERIFY(html.contains("color:#777777;font-style:italic;"));
        QVERIFY(html.contains("// &lt;b&gt;"));
        QVERIFY(!html.contains("<b>"));
        QVERIFY(Ink::highlight("x\ny", "cobol", {}).contains("x<br>y"));
    }

    void commandsColourNameFlagsAndPaths() {
        QCOMPARE(pieces(Ink::commandTokens("FOO=1 sudo npm test -- --grep 'health' src/app.ts | jq .ok && git log -1")),
                 QStringList({"name:sudo", "name:npm", "flag:--", "flag:--grep", "string:'health'", "string:src/app.ts",
                              "name:jq", "string:.ok", "name:git", "flag:-1"}));
        QCOMPARE(joined(Ink::commandTokens("ls -la  > out.txt")), QString("ls -la  > out.txt"));
        QVERIFY(Ink::command("echo \"<x>\"", {{"name", "#00ff00"}}).contains("&lt;x&gt;"));
    }

    void greyThemesStillGetCalmColour() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        const QString path = dir.path() + "/theme/colors.toml";
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        // A grey theme (like the one the user runs), except a real red-ish
        // blue: that one hue is kept, the greys give way.
        f.write("background = \"#101315\"\nred = \"#565d60\"\nyellow = \"#d9dbdc\"\ngreen = \"#9fa5a9\"\n"
                "cyan = \"#707070\"\nblue = \"#3f7fe0\"\nmagenta = \"#aeaeae\"\n");
        f.close();
        QVERIFY(Theme::greyish("#9fa5a9"));
        QVERIFY(Theme::greyish("#707070"));
        QVERIFY(!Theme::greyish("#9ece6a"));
        const QVariantMap ink = Theme::readInk(path);
        for (const char *key : {"run", "edit", "read", "agent", "web", "keyword", "string", "number"}) {
            QVERIFY2(!Theme::greyish(ink.value(key).toString()), key);
            QVERIFY2(Theme::contrast(ink.value(key).toString(), "#191e22") >= 4.5, key);
        }
        // The colourful blue stays the theme's own (only lifted to read).
        QCOMPARE(QColor(ink.value("edit").toString()).hslHue(), QColor("#3f7fe0").hslHue());
        // Kinds still differ from each other.
        QSet<QString> distinct;
        for (const char *key : {"run", "edit", "read", "agent", "web"})
            distinct.insert(ink.value(key).toString());
        QCOMPARE(distinct.size(), 5);
    }

    void inkReadsThePaletteAndAlwaysReads() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        const QString path = dir.path() + "/theme/colors.toml";
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        // A dark blue that doesn't read on a dark surface gets lifted.
        f.write("green = \"#9ece6a\"\nblue = \"#1a2b6d\"\ncyan = \"#7dcfff\"\nmagenta = \"#bb9af7\"\n"
                "yellow = \"#e0af68\"\nred = \"#f7768e\"\n");
        f.close();
        const QVariantMap ink = Theme::readInk(path);
        QCOMPARE(ink.value("run").toString(), QString("#9ece6a"));
        QVERIFY(ink.value("edit").toString() != "#1a2b6d");
        for (const char *key : {"run", "edit", "read", "agent", "web", "keyword", "string", "number"})
            QVERIFY2(Theme::contrast(ink.value(key).toString(), "#191e22") >= 4.5, key);
        // Web is orange: neither the theme's yellow (needs you) nor its red.
        QVERIFY(ink.value("web").toString() != "#e0af68");
        QVERIFY(ink.value("web").toString() != "#f7768e");
        // No theme at all: calm defaults that still read.
        const QVariantMap none = Theme::readInk(dir.path() + "/missing.toml");
        QVERIFY(Theme::contrast(none.value("agent").toString(), "#191e22") >= 4.5);
        QCOMPARE(Theme::readable("#ffffff", "#000000", 4.5), QString("#ffffff"));
        QVERIFY(Theme::contrast(Theme::readable("#202020", "#191e22", 4.5), "#191e22") >= 4.5);
    }
};
