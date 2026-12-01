#pragma once

#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QtTest>

#include "launcher.h"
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
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void editorOpensNvimAtLine() {
        const auto command = Launcher::editorCommand("nvim", "/tmp/a.cpp", 12);
        QCOMPARE(command, (QStringList{"xdg-terminal-exec", "--app-id=org.omarchy.nvim", "-e", "nvim", "+12", "/tmp/a.cpp"}));
        QCOMPARE(Launcher::editorCommand("code", "/tmp/a.cpp", 3), (QStringList{"code", "-g", "/tmp/a.cpp:3"}));
        QCOMPARE(Launcher::editorCommand("nvim", "/tmp/a.cpp", 0).last(), QString("/tmp/a.cpp"));
    }

private:
    static void write(const QString &path, const QByteArray &contents) {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(contents);
    }
};
