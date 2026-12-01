#pragma once

#include <QObject>
#include <QTimer>
#include <QVariantList>

// The git side of War Room: what changed in the session's folder, the diff of
// one file, and staging and committing. Every git call runs in the folder set
// as `path`; when that folder is not inside a repository, `root` is empty and
// `error` says so.
class Repo : public QObject {
    Q_OBJECT
    // The folder the selected chat runs in. Setting it finds the repository
    // root and refreshes.
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    // Absolute path of the repository's top level, or empty.
    Q_PROPERTY(QString root READ root NOTIFY changed)
    Q_PROPERTY(QString branch READ branch NOTIFY changed)
    // One map per changed file, sorted by path:
    //   path        relative to root ("src/main.cpp")
    //   absPath     absolute path
    //   name        file name only ("main.cpp")
    //   dir         directory part, relative, "" at the top ("src")
    //   status      "modified" | "added" | "deleted" | "renamed" | "untracked" | "conflicted"
    //   staged      bool, has changes in the index
    //   unstaged    bool, has changes in the working tree (true for untracked)
    //   additions   int, lines added, HEAD -> working tree (untracked: line count)
    //   deletions   int, lines removed, HEAD -> working tree
    Q_PROPERTY(QVariantList files READ files NOTIFY changed)
    Q_PROPERTY(int stagedCount READ stagedCount NOTIFY changed)
    Q_PROPERTY(int totalAdditions READ totalAdditions NOTIFY changed)
    Q_PROPERTY(int totalDeletions READ totalDeletions NOTIFY changed)
    // Human-readable problem from the last git call, or empty.
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    // `git` is the git executable; tests may pass another.
    explicit Repo(QObject *parent = nullptr, const QString &git = QStringLiteral("git"));

    QString path() const { return m_path; }
    void setPath(const QString &path);
    QString root() const { return m_root; }
    QString branch() const { return m_branch; }
    QVariantList files() const { return m_files; }
    int stagedCount() const;
    int totalAdditions() const;
    int totalDeletions() const;
    QString error() const { return m_error; }

    // Rows to draw for one file. `path` is relative to root or absolute.
    // `mode` is "all" (HEAD -> working tree, the default view), "staged"
    // (HEAD -> index, what a commit would contain) or "unstaged"
    // (index -> working tree). An untracked file comes back as all added
    // lines. A binary file comes back as one row of kind "binary".
    // Each row is a map:
    //   kind     "hunk" | "context" | "added" | "removed" | "binary" | "note"
    //   oldLine  int, line number before, or -1
    //   newLine  int, line number after, or -1
    //   text     the line without its leading +/-/space and without newline;
    //            for "hunk" the function name after @@ if any, else ""
    Q_INVOKABLE QVariantList diff(const QString &path, const QString &mode = QStringLiteral("all"));

    // Pure parser for `git diff` unified output, used by diff() and tests.
    static QVariantList parseUnifiedDiff(const QString &text);
    // Pure parser for `git status --porcelain=v1 -z` output (without counts).
    static QVariantList parseStatus(const QByteArray &porcelainZ);

    Q_INVOKABLE void refresh();
    Q_INVOKABLE bool stage(const QString &path);
    Q_INVOKABLE bool unstage(const QString &path);
    Q_INVOKABLE bool stageAll();
    Q_INVOKABLE bool unstageAll();
    // Commits what is staged. Returns false and sets `error` on failure,
    // including when nothing is staged or the message is blank.
    Q_INVOKABLE bool commit(const QString &message);

    // Files under `folder` whose path matches `query`, best first, as paths
    // relative to `folder`, for @-mentions in the message box like the
    // CLI's. Uses git's file list (so ignored files stay out) and falls back
    // to walking the folder when it is not a repository.
    Q_INVOKABLE QStringList findFiles(const QString &folder, const QString &query, int limit = 30);
    // Pure ranking used by findFiles; public for tests. A file name that
    // starts with the query ranks first, then a file name containing it,
    // then a path containing it, then the query's letters in order.
    static QStringList rankFiles(const QStringList &files, const QString &query, int limit);

signals:
    void pathChanged();
    void changed();
    void errorChanged();
    void committed(const QString &shortHash);

private:
    // Runs git in m_path with a timeout; returns stdout, sets ok and m_error.
    QByteArray run(const QStringList &args, bool *ok = nullptr, int timeoutMs = 8000);
    void setError(const QString &error);

    QString m_git;
    QString m_path, m_root, m_branch, m_error;
    QVariantList m_files;
    QTimer m_poll;
    // findFiles' list for one folder, reused for a few seconds so typing
    // after @ stays quick.
    QString m_listFolder;
    QStringList m_listFiles;
    qint64 m_listTime = 0;
};
