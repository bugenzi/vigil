#include "repo.h"

#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <algorithm>

namespace {

constexpr qint64 kMaxUntrackedBytes = 2 * 1024 * 1024;
constexpr int kMaxUntrackedRows = 5000;

struct GitResult {
    QByteArray out;
    QByteArray err;
    bool started = true;
    bool timedOut = false;
    int exitCode = -1;
    bool ok() const { return started && !timedOut && exitCode == 0; }
};

// One place that spawns git so every call gets the same environment. Optional
// locks are off because polling must never make a user's own `git commit`
// fail with "index.lock exists" just because we ran `git status` at the same
// moment.
GitResult runGit(const QString &git, const QString &cwd, const QStringList &args, int timeoutMs) {
    GitResult result;
    QProcess process;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("GIT_OPTIONAL_LOCKS"), QStringLiteral("0"));
    process.setProcessEnvironment(env);
    if (!cwd.isEmpty())
        process.setWorkingDirectory(cwd);
    process.start(git, QStringList{QStringLiteral("-c"), QStringLiteral("core.quotepath=off")} + args);
    if (!process.waitForStarted(5000)) {
        result.started = false;
        return result;
    }
    process.closeWriteChannel();
    if (!process.waitForFinished(timeoutMs)) {
        result.timedOut = true;
        process.kill();
        process.waitForFinished(2000);
        return result;
    }
    result.out = process.readAllStandardOutput();
    result.err = process.readAllStandardError();
    result.exitCode = process.exitStatus() == QProcess::NormalExit ? process.exitCode() : -1;
    return result;
}

struct CountCacheEntry {
    qint64 size = -1;
    qint64 mtime = -1;
    int lines = 0;
};

// Untracked files are re-counted on every poll, so remember the result until
// the file changes; reading a few large files every two seconds would show up
// in the CPU graph.
int countLines(const QString &absPath) {
    static QHash<QString, CountCacheEntry> cache;
    const QFileInfo info(absPath);
    if (!info.isFile() || info.size() > kMaxUntrackedBytes)
        return 0;
    const auto cached = cache.value(absPath);
    const qint64 mtime = info.lastModified().toMSecsSinceEpoch();
    if (cached.size == info.size() && cached.mtime == mtime)
        return cached.lines;
    QFile file(absPath);
    int lines = 0;
    if (file.open(QIODevice::ReadOnly)) {
        const QByteArray data = file.readAll();
        if (!data.left(8000).contains('\0') && !data.isEmpty()) {
            lines = data.count('\n');
            if (!data.endsWith('\n'))
                ++lines;
        }
    }
    cache.insert(absPath, {info.size(), mtime, lines});
    return lines;
}

QVariantMap row(const QString &kind, int oldLine, int newLine, const QString &text) {
    return {{"kind", kind}, {"oldLine", oldLine}, {"newLine", newLine}, {"text", text}};
}

}  // namespace

Repo::Repo(QObject *parent, const QString &git) : QObject(parent), m_git(git) {
    m_poll.setInterval(2000);
    connect(&m_poll, &QTimer::timeout, this, &Repo::refresh);
}

int Repo::stagedCount() const {
    int n = 0;
    for (const auto &f : m_files)
        n += f.toMap().value("staged").toBool() ? 1 : 0;
    return n;
}

int Repo::totalAdditions() const {
    int n = 0;
    for (const auto &f : m_files)
        n += f.toMap().value("additions").toInt();
    return n;
}

int Repo::totalDeletions() const {
    int n = 0;
    for (const auto &f : m_files)
        n += f.toMap().value("deletions").toInt();
    return n;
}

void Repo::setError(const QString &error) {
    if (m_error == error)
        return;
    m_error = error;
    emit errorChanged();
}

QByteArray Repo::run(const QStringList &args, bool *ok, int timeoutMs) {
    const GitResult r = runGit(m_git, m_root.isEmpty() ? m_path : m_root, args, timeoutMs);
    if (ok)
        *ok = r.ok();
    if (!r.started) {
        setError(tr("Could not run git. Is it installed?"));
    } else if (r.timedOut) {
        setError(tr("git took too long to answer."));
    } else if (r.exitCode != 0) {
        QString message = QString::fromUtf8(r.err).trimmed();
        if (message.isEmpty())
            message = QString::fromUtf8(r.out).trimmed();
        setError(message.isEmpty() ? tr("git failed.") : message);
    }
    return r.out;
}

void Repo::setPath(const QString &path) {
    const bool pathChange = path != m_path;
    const QString oldRoot = m_root;
    m_path = path;
    m_root.clear();
    setError(QString());

    if (!path.isEmpty()) {
        if (QDir(path).exists()) {
            const GitResult r = runGit(m_git, path, {QStringLiteral("rev-parse"), QStringLiteral("--show-toplevel")}, 8000);
            if (!r.started)
                setError(tr("Could not run git. Is it installed?"));
            else if (r.ok())
                m_root = QString::fromUtf8(r.out).trimmed();
        }
        if (m_root.isEmpty() && m_error.isEmpty())
            setError(tr("This folder is not a git repository."));
    }
    if (pathChange)
        emit pathChanged();

    bool emitted = false;
    const auto connection = connect(this, &Repo::changed, this, [&] { emitted = true; });
    refresh();
    disconnect(connection);
    // refresh() only reports differences in files and branch; a different
    // repository with an identical state is still a change for the UI.
    if (!emitted && oldRoot != m_root)
        emit changed();
    if (!m_root.isEmpty())
        m_poll.start();
}

QVariantList Repo::parseStatus(const QByteArray &porcelainZ) {
    QVariantList files;
    const QList<QByteArray> tokens = porcelainZ.split('\0');
    for (int i = 0; i < tokens.size(); ++i) {
        const QByteArray &token = tokens[i];
        if (token.size() < 4)
            continue;
        const char x = token[0], y = token[1];
        if (x == '!')
            continue;
        const QString path = QString::fromUtf8(token.mid(3));
        QString oldPath;
        // With -z a rename or copy is "XY new\0old\0": the destination comes
        // first and the source is a separate token that must be skipped.
        if (x == 'R' || x == 'C' || y == 'R' || y == 'C') {
            if (i + 1 < tokens.size())
                oldPath = QString::fromUtf8(tokens[++i]);
        }

        QString status;
        const bool untracked = x == '?' && y == '?';
        const bool conflicted = x == 'U' || y == 'U' || (x == 'A' && y == 'A') || (x == 'D' && y == 'D');
        if (conflicted)
            status = QStringLiteral("conflicted");
        else if (untracked)
            status = QStringLiteral("untracked");
        else if (x == 'R' || x == 'C' || y == 'R' || y == 'C')
            status = QStringLiteral("renamed");
        else if (x == 'D' || y == 'D')
            status = QStringLiteral("deleted");
        else if (x == 'A' || y == 'A')
            status = QStringLiteral("added");
        else
            status = QStringLiteral("modified");

        const int slash = path.lastIndexOf('/');
        QVariantMap f;
        f["path"] = path;
        f["name"] = slash < 0 ? path : path.mid(slash + 1);
        f["dir"] = slash < 0 ? QString() : path.left(slash);
        f["status"] = status;
        f["staged"] = !untracked && x != ' ';
        f["unstaged"] = untracked || y != ' ';
        f["additions"] = 0;
        f["deletions"] = 0;
        if (!oldPath.isEmpty())
            f["oldPath"] = oldPath;
        files.append(f);
    }
    std::sort(files.begin(), files.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("path").toString() < b.toMap().value("path").toString();
    });
    return files;
}

QVariantList Repo::parseUnifiedDiff(const QString &text) {
    static const QRegularExpression hunkHeader(QStringLiteral(R"(^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@ ?(.*)$)"));
    QVariantList rows;
    const QStringList lines = text.split('\n');
    int oldLine = 0, newLine = 0, oldLeft = 0, newLeft = 0;
    bool sawHunk = false;

    for (const QString &line : lines) {
        if (oldLeft > 0 || newLeft > 0) {
            // Inside a hunk the declared line counts, not the leading
            // characters, decide where it ends: a removed line that begins
            // with "-- " looks exactly like a "--- a/file" header.
            if (line.startsWith('\\')) {
                rows.append(row("note", -1, -1, tr("No newline at end of file")));
            } else if (line.startsWith('+')) {
                rows.append(row("added", -1, newLine++, line.mid(1)));
                --newLeft;
            } else if (line.startsWith('-')) {
                rows.append(row("removed", oldLine++, -1, line.mid(1)));
                --oldLeft;
            } else {
                rows.append(row("context", oldLine++, newLine++, line.mid(1)));
                --oldLeft;
                --newLeft;
            }
            continue;
        }
        if (line.startsWith('\\')) {
            // The marker for the last line of a hunk arrives after the counts
            // reached zero.
            rows.append(row("note", -1, -1, tr("No newline at end of file")));
            continue;
        }
        const auto match = hunkHeader.match(line);
        if (match.hasMatch()) {
            sawHunk = true;
            oldLine = match.captured(1).toInt();
            oldLeft = match.captured(2).isEmpty() ? 1 : match.captured(2).toInt();
            newLine = match.captured(3).toInt();
            newLeft = match.captured(4).isEmpty() ? 1 : match.captured(4).toInt();
            rows.append(row("hunk", -1, -1, match.captured(5)));
        } else if (!sawHunk && line.startsWith(QLatin1String("Binary files "))) {
            rows.append(row("binary", -1, -1, QString()));
        }
    }
    // A binary change that follows text hunks in one pathspec cannot happen
    // (we diff one file), so one binary row is all there is.
    return rows;
}

void Repo::refresh() {
    if (m_root.isEmpty()) {
        m_poll.stop();
        if (!m_files.isEmpty() || !m_branch.isEmpty()) {
            m_files.clear();
            m_branch.clear();
            emit changed();
        }
        return;
    }

    const GitResult head = runGit(m_git, m_root, {"rev-parse", "--verify", "-q", "HEAD"}, 8000);
    if (!head.started) {
        setError(tr("Could not run git. Is it installed?"));
        return;
    }
    const bool hasHead = head.ok();

    QString branch;
    if (hasHead) {
        branch = QString::fromUtf8(runGit(m_git, m_root, {"rev-parse", "--abbrev-ref", "HEAD"}, 8000).out).trimmed();
        if (branch == QLatin1String("HEAD"))  // detached: a hash is more useful than the word HEAD
            branch = QString::fromUtf8(runGit(m_git, m_root, {"rev-parse", "--short", "HEAD"}, 8000).out).trimmed();
    } else {
        branch = QString::fromUtf8(runGit(m_git, m_root, {"symbolic-ref", "--short", "HEAD"}, 8000).out).trimmed();
    }

    bool ok = false;
    const QByteArray statusOut = run({"status", "--porcelain=v1", "-z", "--untracked-files=all"}, &ok);
    if (!ok)
        return;

    QString base = QStringLiteral("HEAD");
    if (!hasHead)
        base = QString::fromUtf8(runGit(m_git, m_root, {"hash-object", "-t", "tree", "/dev/null"}, 8000).out).trimmed();

    // Counts come from numstat in one call rather than one diff per file.
    // With -z a rename is "add\tdel\t\0old\0new\0", so the path field is empty
    // and the next two tokens name the files.
    QHash<QString, QPair<int, int>> counts;
    const QByteArray numstat = run({"diff", "--numstat", "-z", "--no-ext-diff", base}, &ok);
    if (ok) {
        const QList<QByteArray> tokens = numstat.split('\0');
        for (int i = 0; i < tokens.size(); ++i) {
            const QByteArray &t = tokens[i];
            const int a = t.indexOf('\t');
            const int b = a < 0 ? -1 : t.indexOf('\t', a + 1);
            if (b < 0)
                continue;
            const QByteArray add = t.left(a), del = t.mid(a + 1, b - a - 1);
            QByteArray p = t.mid(b + 1);
            if (p.isEmpty()) {
                if (i + 2 >= tokens.size())
                    break;
                p = tokens[i + 2];
                i += 2;
            }
            counts.insert(QString::fromUtf8(p), {add.toInt(), del.toInt()});  // "-" (binary) parses as 0
        }
    }

    QVariantList files = parseStatus(statusOut);
    for (QVariant &v : files) {
        QVariantMap f = v.toMap();
        const QString path = f.value("path").toString();
        f["absPath"] = QDir(m_root).filePath(path);
        if (f.value("status").toString() == QLatin1String("untracked")) {
            f["additions"] = countLines(f.value("absPath").toString());
        } else if (counts.contains(path)) {
            f["additions"] = counts.value(path).first;
            f["deletions"] = counts.value(path).second;
        }
        v = f;
    }

    // Emitting only on a real difference keeps the QML lists from rebuilding
    // (and losing scroll position) every two seconds.
    if (files != m_files || branch != m_branch) {
        m_files = files;
        m_branch = branch;
        emit changed();
    }
}

QVariantList Repo::diff(const QString &path, const QString &mode) {
    if (m_root.isEmpty())
        return {};
    QString rel = path;
    if (QDir::isAbsolutePath(path)) {
        rel = QDir(m_root).relativeFilePath(path);
        if (rel.startsWith(QLatin1String("../"))) {
            // The folder may be reached through a symlink; compare real paths.
            const QString real = QFileInfo(path).canonicalFilePath();
            const QString realRoot = QFileInfo(m_root).canonicalFilePath();
            if (!real.isEmpty() && !realRoot.isEmpty())
                rel = QDir(realRoot).relativeFilePath(real);
        }
    }

    bool isUntracked = false;
    for (const auto &f : m_files) {
        const auto m = f.toMap();
        if (m.value("path").toString() == rel) {
            isUntracked = m.value("status").toString() == QLatin1String("untracked");
            break;
        }
    }

    const auto untrackedRows = [&]() -> QVariantList {
        const QString abs = QDir(m_root).filePath(rel);
        const QFileInfo info(abs);
        QVariantList rows;
        if (info.size() > kMaxUntrackedBytes) {
            rows.append(row("note", -1, -1, tr("This file is too large to show.")));
            return rows;
        }
        QFile file(abs);
        if (!file.open(QIODevice::ReadOnly))
            return rows;
        const QByteArray data = file.readAll();
        if (data.left(8000).contains('\0')) {
            rows.append(row("binary", -1, -1, QString()));
            return rows;
        }
        QList<QByteArray> lines = data.split('\n');
        if (!lines.isEmpty() && lines.last().isEmpty())
            lines.removeLast();
        const int shown = std::min<int>(lines.size(), kMaxUntrackedRows);
        for (int i = 0; i < shown; ++i)
            rows.append(row("added", -1, i + 1, QString::fromUtf8(lines[i])));
        if (shown < lines.size())
            rows.append(row("note", -1, -1, tr("Showing the first %1 lines.").arg(kMaxUntrackedRows)));
        return rows;
    };

    if (isUntracked)
        return mode == QLatin1String("staged") ? QVariantList() : untrackedRows();

    QStringList args{"diff", "--no-color", "--no-ext-diff", "-U3"};
    if (mode == QLatin1String("staged")) {
        args << "--cached";
    } else if (mode != QLatin1String("unstaged")) {
        const GitResult head = runGit(m_git, m_root, {"rev-parse", "--verify", "-q", "HEAD"}, 8000);
        if (head.ok()) {
            args << "HEAD";
        } else {
            // Before the first commit, the empty tree stands in for HEAD.
            args << QString::fromUtf8(runGit(m_git, m_root, {"hash-object", "-t", "tree", "/dev/null"}, 8000).out).trimmed();
        }
    }
    args << "--" << rel;

    bool ok = false;
    const QByteArray out = run(args, &ok);
    if (!ok)
        return {};
    if (out.isEmpty() && mode != QLatin1String("staged") && QFileInfo(QDir(m_root).filePath(rel)).isFile()) {
        // The file list may be a poll behind: a file created a moment ago has
        // no diff because git does not know it yet.
        const GitResult known = runGit(m_git, m_root, {"ls-files", "--error-unmatch", "--", rel}, 8000);
        if (known.started && !known.timedOut && !known.ok())
            return untrackedRows();
    }
    return parseUnifiedDiff(QString::fromUtf8(out));
}

bool Repo::stage(const QString &path) {
    if (m_root.isEmpty())
        return false;
    setError(QString());
    bool ok = false;
    run({"add", "--", QDir::isAbsolutePath(path) ? QDir(m_root).relativeFilePath(path) : path}, &ok);
    refresh();
    return ok;
}

bool Repo::unstage(const QString &path) {
    if (m_root.isEmpty())
        return false;
    setError(QString());
    const QString rel = QDir::isAbsolutePath(path) ? QDir(m_root).relativeFilePath(path) : path;
    const bool hasHead = runGit(m_git, m_root, {"rev-parse", "--verify", "-q", "HEAD"}, 8000).ok();
    bool ok = false;
    if (hasHead)
        run({"restore", "--staged", "--", rel}, &ok);
    else
        // Without a first commit there is nothing to restore from; removing
        // from the index only (never the working file) is the equivalent.
        run({"rm", "--cached", "-r", "-q", "--ignore-unmatch", "--", rel}, &ok);
    refresh();
    return ok;
}

bool Repo::stageAll() {
    if (m_root.isEmpty())
        return false;
    setError(QString());
    bool ok = false;
    run({"add", "-A"}, &ok);
    refresh();
    return ok;
}

bool Repo::unstageAll() {
    if (m_root.isEmpty())
        return false;
    setError(QString());
    const bool hasHead = runGit(m_git, m_root, {"rev-parse", "--verify", "-q", "HEAD"}, 8000).ok();
    bool ok = false;
    if (hasHead)
        run({"restore", "--staged", "--", "."}, &ok);
    else
        run({"rm", "--cached", "-r", "-q", "--ignore-unmatch", "--", "."}, &ok);
    refresh();
    return ok;
}

bool Repo::commit(const QString &message) {
    if (m_root.isEmpty())
        return false;
    setError(QString());
    if (message.trimmed().isEmpty()) {
        setError(tr("Write a commit message first."));
        return false;
    }
    // `diff --cached --quiet` exits 0 when the index matches HEAD.
    const GitResult staged = runGit(m_git, m_root, {"diff", "--cached", "--quiet"}, 8000);
    if (staged.ok()) {
        setError(tr("Nothing is staged to commit."));
        return false;
    }
    bool ok = false;
    run({"commit", "-m", message}, &ok, 60000);
    if (!ok) {
        refresh();
        return false;
    }
    const QString hash = QString::fromUtf8(run({"rev-parse", "--short", "HEAD"}).trimmed());
    refresh();
    emit committed(hash);
    return true;
}

QStringList Repo::rankFiles(const QStringList &files, const QString &query, int limit) {
    const QString q = query.trimmed().toLower();
    if (q.isEmpty())
        return files.mid(0, limit);
    // Letters of the query in order, like most fuzzy finders.
    auto inOrder = [&q](const QString &s) {
        int at = 0;
        for (const QChar c : s) {
            if (at < q.size() && c == q.at(at))
                ++at;
        }
        return at == q.size();
    };
    QList<QPair<int, QString>> scored;
    for (const QString &file : files) {
        const QString lower = file.toLower();
        const QString name = lower.section('/', -1);
        int score;
        if (name.startsWith(q))
            score = 0;
        else if (name.contains(q))
            score = 1;
        else if (lower.contains(q))
            score = 2;
        else if (inOrder(lower))
            score = 3;
        else
            continue;
        scored.append({score, file});
    }
    // Within a rank, shorter paths first: they are usually the ones meant.
    std::stable_sort(scored.begin(), scored.end(), [](const auto &a, const auto &b) {
        return a.first != b.first ? a.first < b.first : a.second.size() < b.second.size();
    });
    QStringList out;
    for (int i = 0; i < scored.size() && out.size() < limit; ++i)
        out << scored.at(i).second;
    return out;
}

QStringList Repo::findFiles(const QString &folder, const QString &query, int limit) {
    if (folder.isEmpty() || !QFileInfo(folder).isDir())
        return {};
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (folder != m_listFolder || now - m_listTime > 5000) {
        QStringList files;
        QProcess git;
        git.setWorkingDirectory(folder);
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert("GIT_OPTIONAL_LOCKS", "0");
        git.setProcessEnvironment(env);
        // Paths come out relative to the folder, ignored files left out.
        git.start(m_git, {"-c", "core.quotepath=off", "ls-files", "--cached", "--others", "--exclude-standard"});
        if (git.waitForFinished(4000) && git.exitStatus() == QProcess::NormalExit && git.exitCode() == 0) {
            files = QString::fromUtf8(git.readAllStandardOutput()).split('\n', Qt::SkipEmptyParts);
        } else {
            if (git.state() != QProcess::NotRunning)
                git.kill();
            // Not a repository: walk the folder, skipping heavy folders that
            // are almost never what someone means to mention.
            static const QStringList skip{".git", "node_modules", "build", "dist", ".cache", "target", ".venv"};
            QDirIterator it(folder, QDir::Files | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
            const QDir base(folder);
            while (it.hasNext() && files.size() < 5000) {
                const QString rel = base.relativeFilePath(it.next());
                const QStringList parts = rel.split('/');
                bool skipped = false;
                for (int i = 0; i + 1 < parts.size(); ++i)
                    if (skip.contains(parts.at(i)) || parts.at(i).startsWith('.')) {
                        skipped = true;
                        break;
                    }
                if (!skipped)
                    files << rel;
            }
        }
        m_listFolder = folder;
        m_listFiles = files;
        m_listTime = now;
    }
    return rankFiles(m_listFiles, query, limit);
}
