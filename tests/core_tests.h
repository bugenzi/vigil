#pragma once

#include <QClipboard>
#include <QDir>
#include <QGuiApplication>
#include <QImage>
#include <QFile>
#include <QTemporaryDir>
#include <QTextBlock>
#include <QTextDocument>
#include <QtTest>

#include "chat.h"
#include "launcher.h"
#include "voice.h"
#include "theme.h"
#include "translator.h"

class CoreTests : public QObject {
    Q_OBJECT

private slots:
    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QString("black"));
    }

    void themeReadsAccent() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        write(dir.path() + "/theme/colors.toml", "accent = \"#112233\"\n");
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QString("#112233"));
        QCOMPARE(theme.accentForeground(), QString("white"));
        // No yellow in the theme: a warm default.
        QCOMPARE(theme.attention(), QString("#E5C07B"));
    }

    void themeReadsAttention() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        write(dir.path() + "/theme/colors.toml", "accent = \"#112233\"\nbright_yellow = \"#000000\"\nyellow = \"#d9dbdc\"\n");
        Theme theme(dir.path());
        QCOMPARE(theme.attention(), QString("#d9dbdc"));
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void pastedImageIsSavedAsFile() {
        QTemporaryDir dir;
        Launcher launcher;
        QImage image(4, 3, QImage::Format_RGB32);
        image.fill(Qt::red);
        QGuiApplication::clipboard()->setImage(image);
        QVERIFY(launcher.clipboardHasImage());
        const QString first = launcher.pasteImage(dir.path());
        const QString second = launcher.pasteImage(dir.path());
        QVERIFY(!first.isEmpty());
        QVERIFY(first != second);  // two quick pastes never overwrite
        QCOMPARE(QImage(first).size(), QSize(4, 3));
        QVERIFY(!QFile::exists(first + ".part"));
        QVERIFY(launcher.isImage(first));
        QVERIFY(!launcher.isImage("/tmp/notes.txt"));

        QGuiApplication::clipboard()->setText("just words");
        QVERIFY(!launcher.clipboardHasImage());
        QVERIFY(launcher.pasteImage(dir.path()).isEmpty());
    }

    void ownCommandsAndSkillsAreListed() {
        QTemporaryDir project, home;
        auto put = [](const QString &path, const QByteArray &text) {
            QDir().mkpath(QFileInfo(path).path());
            QFile f(path);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(text);
        };
        put(project.path() + "/commands/ship.md", "---\ndescription: \"Ship it\"\n---\nDo it.\n");
        put(project.path() + "/commands/git/tidy.md", "# Tidy the branch\n");
        put(home.path() + "/commands/ship.md", "---\ndescription: Mine\n---\n");
        put(home.path() + "/skills/notes/SKILL.md", "---\nname: notes\ndescription: Take notes\n---\n");
        const QVariantList list = Launcher::commandsIn({project.path(), home.path()});
        QCOMPARE(list.size(), 3);
        QCOMPARE(list[0].toMap().value("name").toString(), QString("/git:tidy"));
        QCOMPARE(list[0].toMap().value("hint").toString(), QString("Tidy the branch"));
        QCOMPARE(list[1].toMap().value("name").toString(), QString("/ship"));
        QCOMPARE(list[1].toMap().value("hint").toString(), QString("Ship it"));
        QCOMPARE(list[2].toMap().value("name").toString(), QString("/notes"));
        QCOMPARE(list[2].toMap().value("hint").toString(), QString("Take notes"));
    }
    void slashMatchesFuzzily() {
        // No words yet: everything matches.
        QCOMPARE(Launcher::fuzzyScore("/", "/review"), 1);
        // Same name, then a start, a word start, anywhere, in order.
        const int same = Launcher::fuzzyScore("/review", "/review");
        const int start = Launcher::fuzzyScore("/rev", "/review");
        const int word = Launcher::fuzzyScore("/con", "omarchy-contribute");
        const int inside = Launcher::fuzzyScore("tribu", "omarchy-contribute");
        const int letters = Launcher::fuzzyScore("mkth", "omarchy-make-theme");
        const int described = Launcher::fuzzyScore("hyprland", "omarchy", "Hyprland, keybindings, monitors");
        QVERIFY(same > start);
        QVERIFY(start > word);
        QVERIFY(word > inside);
        QVERIFY(inside > letters);
        QVERIFY(letters > described);
        QVERIFY(described > 0);
        // Case never matters; a plugin's prefix is part of its name.
        QVERIFY(Launcher::fuzzyScore("/REV", "/review") > 0);
        QVERIFY(Launcher::fuzzyScore("sec", "claude-security:threat-model") > 0);
        QVERIFY(Launcher::fuzzyScore("threat", "claude-security:threat-model") > 600);
        // Short words in a description don't count, and missing letters fail.
        QCOMPARE(Launcher::fuzzyScore("hq", "omarchy", "hq is short"), -1);
        QCOMPARE(Launcher::fuzzyScore("zzz", "review", "reviews code"), -1);
        // A shorter name wins among starts: /plan before /planning-poker.
        QVERIFY(Launcher::fuzzyScore("pla", "plan") > Launcher::fuzzyScore("pla", "planning-poker"));
    }

    void skillsAreGroupedBySource() {
        QTemporaryDir project, home;
        auto put = [](const QString &path, const QByteArray &text) {
            QDir().mkpath(QFileInfo(path).path());
            QFile f(path);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(text);
        };
        put(project.path() + "/skills/deploy/SKILL.md", "---\ndescription: Ship it\n---\n");
        put(home.path() + "/skills/notes/SKILL.md", "---\ndescription: Take notes\n---\n");
        put(home.path() + "/skills/folded/SKILL.md", "---\ndescription: >\n  Spans two\n  lines.\nname: folded\n---\n");
        put(home.path() + "/skills/synced/abc/pdf/SKILL.md", "---\ndescription: PDFs\n---\n");
        put(home.path() + "/skills/empty/README.md", "not a skill");
        put(home.path() + "/plugins/p1/skills/lint/SKILL.md", "# Lint things\n");
        put(home.path() + "/plugins/installed_plugins.json",
            "{\"plugins\":{\"tidy@market\":[{\"installPath\":\"" + home.path().toUtf8() + "/plugins/p1\"}]}}");
        const QVariantList list = Launcher::skillsIn(project.path(), home.path());
        QStringList got;
        for (const QVariant &v : list) {
            const QVariantMap m = v.toMap();
            got << m.value("name").toString() + "|" + m.value("source").toString() + "|" +
                       (m.value("custom").toBool() ? "custom" : "-") + "|" + m.value("hint").toString();
        }
        QCOMPARE(got, QStringList({"deploy|project|custom|Ship it", "folded|yours|custom|Spans two lines.",
                                   "notes|yours|custom|Take notes",
                                   "pdf|anthropic|-|PDFs", "tidy:lint|plugin|-|Lint things"}));
    }
    void linksAreRecolored() {
        QTextDocument doc;
        doc.setMarkdown("See [the docs](https://example.com) and plain text.");
        const QColor link("#e8d27a");
        Launcher::colorLinksIn(&doc, link);
        int links = 0, plain = 0;
        for (QTextBlock b = doc.begin(); b.isValid(); b = b.next())
            for (auto it = b.begin(); !it.atEnd(); ++it) {
                const QTextCharFormat f = it.fragment().charFormat();
                if (f.isAnchor()) {
                    ++links;
                    QCOMPARE(f.foreground().color(), link);
                    QVERIFY(f.fontUnderline());
                } else {
                    ++plain;
                    QVERIFY(f.foreground().color() != link);
                }
            }
        QCOMPARE(links, 1);
        QVERIFY(plain > 0);
    }
    void editorOpensNvimAtLine() {
        const auto command = Launcher::editorCommand("nvim", "/tmp/a.cpp", 12);
        QCOMPARE(command, (QStringList{"xdg-terminal-exec", "--app-id=org.omarchy.nvim", "-e", "nvim", "+12", "/tmp/a.cpp"}));
        QCOMPARE(Launcher::editorCommand("code", "/tmp/a.cpp", 3), (QStringList{"code", "-g", "/tmp/a.cpp:3"}));
        QCOMPARE(Launcher::editorCommand("nvim", "/tmp/a.cpp", 0).last(), QString("/tmp/a.cpp"));
    }

    void voiceReadsSuperwhisperPhase() {
        QCOMPARE(Voice::phaseFromStatus("{\"phase\":\"idle\"}"), QString("idle"));
        QCOMPARE(Voice::phaseFromStatus("{\"phase\":\"recording\"}"), QString("recording"));
        QCOMPARE(Voice::phaseFromStatus("{\"phase\":\"transcribing\"}"), QString("processing"));
        QCOMPARE(Voice::phaseFromStatus("not json"), QString("idle"));
    }

    void voiceWithoutSuperwhisperSaysSo() {
        Voice voice(nullptr, "/nonexistent/superwhisper");
        voice.toggle();
        QVERIFY(!voice.listening());
        QTRY_VERIFY(!voice.available());
    }

    void plainWordsAddsAnInstruction() {
        Chat chat(nullptr, "/bin/true");
        QVERIFY(!chat.arguments("", "hi").contains("--append-system-prompt"));
        chat.setPlainWords(true);
        const QStringList args = chat.arguments("", "hi");
        const int at = args.indexOf("--append-system-prompt");
        QVERIFY(at > 0);
        QCOMPARE(args.value(at + 1), Chat::plainWordsPrompt());
    }

private:
    static void write(const QString &path, const QByteArray &contents) {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(contents);
    }
};
