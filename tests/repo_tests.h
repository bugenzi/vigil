#pragma once

#include <QDir>
#include <QFile>
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

#include "repo.h"

class RepoTests : public QObject {
    Q_OBJECT

private slots:
    void parsesHunksAndLineNumbers() {
        const QString text =
            "diff --git a/f.txt b/f.txt\n"
            "index 111..222 100644\n"
            "--- a/f.txt\n"
            "+++ b/f.txt\n"
            "@@ -1,4 +1,4 @@ int main()\n"
            " one\n"
            "-two\n"
            "+TWO\n"
            " three\n"
            " four\n"
            "@@ -10 +10,2 @@\n"
            " ten\n"
            "+eleven\n";
        const QVariantList rows = Repo::parseUnifiedDiff(text);
        QCOMPARE(rows.size(), 9);
        QCOMPARE(kind(rows, 0), QString("hunk"));
        QCOMPARE(text_(rows, 0), QString("int main()"));
        QCOMPARE(kind(rows, 1), QString("context"));
        QCOMPARE(old(rows, 1), 1);
        QCOMPARE(neu(rows, 1), 1);
        QCOMPARE(kind(rows, 2), QString("removed"));
        QCOMPARE(old(rows, 2), 2);
        QCOMPARE(neu(rows, 2), -1);
        QCOMPARE(text_(rows, 2), QString("two"));
        QCOMPARE(kind(rows, 3), QString("added"));
        QCOMPARE(old(rows, 3), -1);
        QCOMPARE(neu(rows, 3), 2);
        QCOMPARE(old(rows, 5), 4);
        QCOMPARE(neu(rows, 5), 4);
        QCOMPARE(kind(rows, 6), QString("hunk"));
        QCOMPARE(text_(rows, 6), QString(""));
        QCOMPARE(old(rows, 7), 10);
        QCOMPARE(neu(rows, 7), 10);
        QCOMPARE(neu(rows, 8), 11);
    }

    void removedLineThatLooksLikeAHeader() {
        // "-- x" removed becomes "--- x" in the diff; it must stay a row.
        const QString text =
            "--- a/f\n+++ b/f\n@@ -1,2 +1,1 @@\n--- x\n keep\n";
        const QVariantList rows = Repo::parseUnifiedDiff(text);
        QCOMPARE(rows.size(), 3);
        QCOMPARE(kind(rows, 1), QString("removed"));
        QCOMPARE(text_(rows, 1), QString("-- x"));
    }

    void parsesNoNewlineMarker() {
        const QString text =
            "@@ -1 +1 @@\n"
            "-old\n"
            "\\ No newline at end of file\n"
            "+new\n"
            "\\ No newline at end of file\n";
        const QVariantList rows = Repo::parseUnifiedDiff(text);
        QCOMPARE(rows.size(), 5);
        QCOMPARE(kind(rows, 2), QString("note"));
        QCOMPARE(kind(rows, 3), QString("added"));
        QCOMPARE(kind(rows, 4), QString("note"));
    }

    void parsesBinaryAndEmpty() {
        const auto rows = Repo::parseUnifiedDiff("diff --git a/x.png b/x.png\nBinary files a/x.png and b/x.png differ\n");
        QCOMPARE(rows.size(), 1);
        QCOMPARE(kind(rows, 0), QString("binary"));
        QVERIFY(Repo::parseUnifiedDiff("").isEmpty());
    }

    void parsesStatus() {
        const QByteArray z = QByteArray(" M src/a.cpp") + '\0' + "M  b.txt" + '\0' + "MM c.txt" + '\0' + "?? new dir/n.txt" + '\0'
                             + "R  renamed.txt" + '\0' + "old name.txt" + '\0' + " D gone.txt" + '\0' + "A  added.txt" + '\0'
                             + "UU conflict.txt" + '\0';
        const QVariantList files = Repo::parseStatus(z);
        QCOMPARE(files.size(), 8);  // the rename's old path must not become a row

        const auto a = byPath(files, "src/a.cpp");
        QCOMPARE(a["status"].toString(), QString("modified"));
        QCOMPARE(a["name"].toString(), QString("a.cpp"));
        QCOMPARE(a["dir"].toString(), QString("src"));
        QVERIFY(!a["staged"].toBool());
        QVERIFY(a["unstaged"].toBool());

        const auto b = byPath(files, "b.txt");
        QVERIFY(b["staged"].toBool());
        QVERIFY(!b["unstaged"].toBool());
        QCOMPARE(b["dir"].toString(), QString(""));

        const auto c = byPath(files, "c.txt");
        QVERIFY(c["staged"].toBool());
        QVERIFY(c["unstaged"].toBool());

        const auto n = byPath(files, "new dir/n.txt");
        QCOMPARE(n["status"].toString(), QString("untracked"));
        QVERIFY(!n["staged"].toBool());
        QVERIFY(n["unstaged"].toBool());
        QCOMPARE(n["dir"].toString(), QString("new dir"));

        const auto r = byPath(files, "renamed.txt");
        QCOMPARE(r["status"].toString(), QString("renamed"));
        QCOMPARE(r["oldPath"].toString(), QString("old name.txt"));
        QVERIFY(byPath(files, "old name.txt").isEmpty());

        QCOMPARE(byPath(files, "gone.txt")["status"].toString(), QString("deleted"));
        QCOMPARE(byPath(files, "added.txt")["status"].toString(), QString("added"));
        QCOMPARE(byPath(files, "conflict.txt")["status"].toString(), QString("conflicted"));

        // Sorted by path.
        QStringList paths;
        for (const auto &f : files)
            paths << f.toMap()["path"].toString();
        QStringList sorted = paths;
        sorted.sort();
        QCOMPARE(paths, sorted);
    }

    void notARepository() {
        QTemporaryDir dir;
        Repo repo;
        repo.setPath(dir.path());
        QCOMPARE(repo.root(), QString());
        QVERIFY(repo.files().isEmpty());
        QCOMPARE(repo.error(), QString("This folder is not a git repository."));
        repo.setPath(QString());
        QCOMPARE(repo.error(), QString());
    }

    void workflowInTemporaryRepository() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString p = dir.path();
        git(p, {"init", "-q", "-b", "main"});
        git(p, {"config", "user.name", "Test Person"});
        git(p, {"config", "user.email", "test@example.invalid"});
        git(p, {"config", "commit.gpgsign", "false"});

        Repo repo;
        repo.setPath(p);
        QVERIFY(!repo.root().isEmpty());
        QCOMPARE(repo.branch(), QString("main"));  // no commits yet

        // A first commit so there is a HEAD.
        write(p + "/notes.txt", "alpha\nbeta\ngamma\n");
        write(p + "/keep.txt", "stays\n");
        QVERIFY(repo.stageAll());
        QCOMPARE(repo.stagedCount(), 2);
        QVERIFY(repo.commit("Add notes"));
        QCOMPARE(repo.stagedCount(), 0);
        QVERIFY(repo.files().isEmpty());
        QCOMPARE(repo.branch(), QString("main"));

        // Change one file, add an untracked one.
        write(p + "/notes.txt", "alpha\nBETA\ngamma\ndelta\n");
        QDir(p).mkpath("sub");
        write(p + "/sub/new.txt", "one\ntwo\nthree");  // no trailing newline
        repo.refresh();

        QCOMPARE(repo.files().size(), 2);
        const auto notes = byPath(repo.files(), "notes.txt");
        QCOMPARE(notes["status"].toString(), QString("modified"));
        QCOMPARE(notes["additions"].toInt(), 2);
        QCOMPARE(notes["deletions"].toInt(), 1);
        QVERIFY(notes["absPath"].toString().endsWith("/notes.txt"));
        const auto fresh = byPath(repo.files(), "sub/new.txt");
        QCOMPARE(fresh["status"].toString(), QString("untracked"));
        QCOMPARE(fresh["additions"].toInt(), 3);
        QCOMPARE(repo.totalAdditions(), 5);
        QCOMPARE(repo.totalDeletions(), 1);

        // Polling-style refresh must not emit when nothing changed.
        QSignalSpy changed(&repo, &Repo::changed);
        repo.refresh();
        QCOMPARE(changed.count(), 0);

        // Diff modes.
        QVariantList all = repo.diff("notes.txt", "all");
        QVERIFY(count(all, "added") == 2 && count(all, "removed") == 1);
        QVERIFY(repo.diff("notes.txt", "staged").isEmpty());
        QCOMPARE(count(repo.diff("notes.txt", "unstaged"), "added"), 2);
        QCOMPARE(repo.diff(p + "/notes.txt", "all").size(), all.size());  // absolute path works

        const QVariantList untrackedRows = repo.diff("sub/new.txt");
        QCOMPARE(untrackedRows.size(), 3);
        QCOMPARE(kind(untrackedRows, 2), QString("added"));
        QCOMPARE(neu(untrackedRows, 2), 3);
        QCOMPARE(text_(untrackedRows, 2), QString("three"));

        // Stage then unstage.
        QVERIFY(repo.stage("notes.txt"));
        QCOMPARE(repo.stagedCount(), 1);
        QVERIFY(byPath(repo.files(), "notes.txt")["staged"].toBool());
        QVERIFY(!byPath(repo.files(), "notes.txt")["unstaged"].toBool());
        QCOMPARE(count(repo.diff("notes.txt", "staged"), "added"), 2);
        QVERIFY(repo.diff("notes.txt", "unstaged").isEmpty());
        QVERIFY(repo.unstage("notes.txt"));
        QCOMPARE(repo.stagedCount(), 0);

        // Commit failures: nothing staged, blank message.
        QVERIFY(!repo.commit("Nothing here"));
        QVERIFY(!repo.error().isEmpty());
        QVERIFY(repo.stage("notes.txt"));
        QVERIFY(!repo.commit("   \n"));
        QVERIFY(!repo.error().isEmpty());
        QCOMPARE(repo.stagedCount(), 1);

        // A real commit emits committed() with a short hash and leaves the
        // untracked file alone.
        QSignalSpy committed(&repo, &Repo::committed);
        QVERIFY(repo.commit("Edit notes"));
        QCOMPARE(committed.count(), 1);
        QVERIFY(committed.first().first().toString().size() >= 7);
        QCOMPARE(repo.error(), QString());
        QCOMPARE(repo.files().size(), 1);
        QCOMPARE(byPath(repo.files(), "sub/new.txt")["status"].toString(), QString("untracked"));
        QCOMPARE(read(p + "/notes.txt"), QByteArray("alpha\nBETA\ngamma\ndelta\n"));

        // Binary file.
        write(p + "/bin.dat", QByteArray("a\0b\0", 4));
        repo.stageAll();
        git(p, {"commit", "-q", "-m", "binary"});
        write(p + "/bin.dat", QByteArray("c\0d\0e", 5));
        repo.refresh();
        const QVariantList binary = repo.diff("bin.dat");
        QCOMPARE(binary.size(), 1);
        QCOMPARE(kind(binary, 0), QString("binary"));
    }

    void worksBeforeFirstCommit() {
        QTemporaryDir dir;
        const QString p = dir.path();
        git(p, {"init", "-q", "-b", "main"});
        write(p + "/a.txt", "x\ny\n");
        Repo repo;
        repo.setPath(p);
        QCOMPARE(repo.files().size(), 1);
        QVERIFY(repo.stage("a.txt"));
        QCOMPARE(byPath(repo.files(), "a.txt")["additions"].toInt(), 2);
        QCOMPARE(count(repo.diff("a.txt", "all"), "added"), 2);
        QVERIFY(repo.unstage("a.txt"));
        QCOMPARE(repo.stagedCount(), 0);
        QCOMPARE(byPath(repo.files(), "a.txt")["status"].toString(), QString("untracked"));
        QCOMPARE(read(p + "/a.txt"), QByteArray("x\ny\n"));  // working file untouched
    }

    void ranksFilesForMentions() {
        const QStringList files{"src/deep/nested/queue_helper.ts", "docs/queue.md", "src/queue.ts",
                                "src/main.ts", "README.md", "src/q/u/e.ts"};
        const QStringList ranked = Repo::rankFiles(files, "queue", 10);
        // Name starts with the query, shorter path first; then a name that
        // only contains it is not present, so letters-in-order come last.
        QCOMPARE(ranked.mid(0, 3), (QStringList{"src/queue.ts", "docs/queue.md", "src/deep/nested/queue_helper.ts"}));
        QVERIFY(!ranked.contains("src/main.ts"));
        QVERIFY(Repo::rankFiles(files, "QUE", 10).contains("src/q/u/e.ts"));
        QCOMPARE(Repo::rankFiles(files, "", 2).size(), 2);
        QCOMPARE(Repo::rankFiles(files, "zzz", 10), QStringList());
    }

    void findsFilesInRepoAndPlainFolder() {
        QTemporaryDir dir;
        const QString p = dir.path();
        QDir(p).mkpath("src");
        QDir(p).mkpath("node_modules/pkg");
        write(p + "/src/app.ts", "x");
        write(p + "/node_modules/pkg/app.js", "x");
        Repo repo;
        // A plain folder is walked, skipping node_modules.
        QCOMPARE(repo.findFiles(p, "app"), QStringList{"src/app.ts"});

        // In a repository, ignored files stay out and untracked ones count.
        QTemporaryDir dir2;
        const QString r = dir2.path();
        git(r, {"init", "-q", "-b", "main"});
        write(r + "/.gitignore", "secret.txt\n");
        write(r + "/secret.txt", "x");
        write(r + "/notes.txt", "x");
        QCOMPARE(repo.findFiles(r, "txt"), QStringList{"notes.txt"});
        QVERIFY(repo.findFiles(p + "/missing", "a").isEmpty());
    }

private:
    static QString kind(const QVariantList &rows, int i) { return rows[i].toMap()["kind"].toString(); }
    static QString text_(const QVariantList &rows, int i) { return rows[i].toMap()["text"].toString(); }
    static int old(const QVariantList &rows, int i) { return rows[i].toMap()["oldLine"].toInt(); }
    static int neu(const QVariantList &rows, int i) { return rows[i].toMap()["newLine"].toInt(); }

    static int count(const QVariantList &rows, const QString &k) {
        int n = 0;
        for (const auto &r : rows)
            n += r.toMap()["kind"].toString() == k ? 1 : 0;
        return n;
    }

    static QVariantMap byPath(const QVariantList &files, const QString &path) {
        for (const auto &f : files)
            if (f.toMap()["path"].toString() == path)
                return f.toMap();
        return {};
    }

    static void git(const QString &dir, const QStringList &args) {
        QProcess process;
        process.setWorkingDirectory(dir);
        process.start("git", args);
        QVERIFY2(process.waitForFinished(15000), "git did not finish");
        QVERIFY2(process.exitCode() == 0, process.readAllStandardError().constData());
    }

    static void write(const QString &path, const QByteArray &contents) {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(contents);
    }

    static QByteArray read(const QString &path) {
        QFile file(path);
        return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
    }
};
